import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/raster_sink.dart';
import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/image/jpeg_strip.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/page_rasterizer.dart';
import 'package:fluffy_pdf/src/raster/raster_job.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';
import 'package:fluffy_pdf/src/raster/strip_splitter.dart';

/// The pixels of a strip of [rows], from [row] of the ticket's rows on, or
/// null if they were given up.
///
/// They are copied on the way, which costs less than it saves: memory that
/// changes hands is not on Dart's heap, and is freed much later.
typedef RasterPart = ({
  RasterTicket ticket,
  int row,
  int rows,
  Uint32List? pixels,
});

/// Draws pages in several isolates at once, each doing a strip at a time.
///
/// It lives next to the engine. The pixels go straight to [pixels], so that
/// neither the engine nor the UI has to pass a page on.
final class RasterPool implements RasterSink {
  RasterPool(this.pixels);

  /// Receives a [RasterPart] for every strip.
  final SendPort pixels;

  /// Leaves cores for the engine, the UI and the GPU's thread.
  static final int _size = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);

  late final List<_Worker> _workers = [
    for (var i = 0; i < _size; i++) _Worker(pixels, _handOut),
  ];
  final Queue<RasterJob> _waiting = Queue();
  int _nextId = 1;

  /// Gives every worker one strip to draw and one to go on with. More would
  /// leave strips waiting for a slow core while a fast one is idle.
  void _handOut() {
    for (var held = 0; held < 2; held++) {
      for (final worker in _workers) {
        if (_waiting.isEmpty) return;
        if (worker.held <= held) worker.draw(_waiting.removeFirst());
      }
    }
  }

  @override
  void start() => _workers.length;

  @override
  void giveUp(int id) => _waiting.removeWhere((job) {
    final ticket = job.ticket;
    if (ticket.id != id) return false;
    final RasterPart part = (
      ticket: ticket,
      row: job.top - ticket.top,
      rows: job.height,
      pixels: null,
    );
    pixels.send(part);
    return true;
  });

  @override
  void draw(
    PageOps page,
    GlyphSprites sprites,
    RasterTicket ticket,
    int paper,
  ) {
    final strips = splitPage(
      page,
      ticket.scale,
      left: ticket.left,
      top: ticket.top,
      right: ticket.left + ticket.width,
      bottom: ticket.top + ticket.height,
      // Some strips hold more than others, so there are more than workers.
      stripHeight: (ticket.height / (_size * 4)).ceil().clamp(48, 4096),
    );
    for (final strip in strips) {
      _waiting.add(
        PageJob(
          ticket,
          strip.top,
          strip.height,
          strip.page,
          sprites,
          paper,
        ),
      );
    }
    _handOut();
  }

  @override
  void decode(
    JpegIndex photo,
    RasterTicket ticket,
    int eighths,
    ColorProfile? profile,
  ) {
    final unitHeight = photo.blocksDown * eighths;
    final column = ticket.left ~/ (photo.blocksAcross * eighths);
    final bottom = ticket.top + ticket.height;
    final first = ticket.top ~/ unitHeight;
    final end = math.min(
      photo.unitsHigh,
      (bottom + unitHeight - 1) ~/ unitHeight,
    );
    final rows = math.max(1, (end - first + _size * 3 - 1) ~/ (_size * 3));
    for (var from = first; from < end; from += rows) {
      final to = math.min(end, from + rows);
      // Strips are decoded while the index of the next ones is made.
      photo.extend(to);
      final top = math.max(ticket.top, from * unitHeight);
      _waiting.add(
        PhotoJob(
          ticket,
          top,
          math.min(bottom, to * unitHeight) - top,
          photo.strip(from, to, column),
          eighths,
          profile,
        ),
      );
      _handOut();
    }
  }

  @override
  RasterTicket ticket({
    required double scale,
    required int left,
    required int top,
    required int width,
    required int height,
  }) => (
    id: _nextId++,
    scale: scale,
    left: left,
    top: top,
    width: width,
    height: height,
  );
}

final class _Worker {
  _Worker(SendPort pixels, this.onDone) {
    _replies.handler = _receive;
    unawaited(
      Isolate.spawn(_run, (
        _replies.sendPort,
        pixels,
      ), debugName: 'fluffy_pdf raster'),
    );
  }

  final RawReceivePort _replies = RawReceivePort()..keepIsolateAlive = false;
  final List<RasterJob> _early = [];
  SendPort? _jobs;

  /// Called when a strip is done.
  final void Function() onDone;

  /// How many strips it was given and has not drawn yet.
  int held = 0;

  void draw(RasterJob job) {
    held++;
    final jobs = _jobs;
    if (jobs == null) return _early.add(job);
    jobs.send(job);
  }

  void _receive(Object? message) {
    switch (message) {
      case final SendPort port:
        _jobs = port;
        _early.forEach(port.send);
        _early.clear();
      case null:
        held--;
        onDone();
    }
  }

  static void _run((SendPort, SendPort) ports) {
    final (replies, pixels) = ports;
    final rasterizer = PageRasterizer();
    var buffer = Uint32List(0);
    final jobs = RawReceivePort();
    jobs.handler = (Object? message) {
      if (message is! RasterJob) return;
      final ticket = message.ticket;
      final size = ticket.width * message.height;
      // Sending a part of an array would send all of it.
      if (buffer.length != size) buffer = Uint32List(size);
      switch (message) {
        case PageJob(:final page, :final sprites, :final paper):
          rasterizer.draw(
            page,
            sprites,
            ticket.scale,
            ticket.left,
            message.top,
            ticket.width,
            message.height,
            paper,
            target: buffer,
          );
        case PhotoJob(:final strip, :final eighths, :final profile):
          decodeJpegStrip(
            strip,
            eighths: eighths,
            left: ticket.left,
            top: message.top,
            right: ticket.left + ticket.width,
            bottom: message.top + message.height,
            target: buffer,
          );
          profile?.convert(buffer);
      }
      final RasterPart part = (
        ticket: ticket,
        row: message.top - ticket.top,
        rows: message.height,
        pixels: buffer,
      );
      pixels.send(part);
      replies.send(null);
    };
    replies.send(jobs.sendPort);
  }
}
