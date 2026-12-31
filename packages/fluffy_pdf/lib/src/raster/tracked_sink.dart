import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/raster_sink.dart';
import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';

/// Remembers which images were started, for calls that cannot be finished.
final class TrackedSink implements RasterSink {
  TrackedSink(this._sink);

  final RasterSink _sink;
  final List<RasterTicket> started = [];

  @override
  void start() => _sink.start();

  @override
  RasterTicket ticket({
    required double scale,
    required int left,
    required int top,
    required int width,
    required int height,
  }) => _sink.ticket(
    scale: scale,
    left: left,
    top: top,
    width: width,
    height: height,
  );

  @override
  void draw(
    PageOps page,
    GlyphSprites sprites,
    RasterTicket ticket,
    int paper,
  ) {
    started.add(ticket);
    _sink.draw(page, sprites, ticket, paper);
  }

  @override
  void decode(
    JpegIndex photo,
    RasterTicket ticket,
    int eighths,
    ColorProfile? profile,
  ) {
    started.add(ticket);
    _sink.decode(photo, ticket, eighths, profile);
  }

  @override
  void giveUp(int id) => _sink.giveUp(id);
}
