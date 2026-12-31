import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/scratch.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';

/// Receives the RGBA [pixels] of a strip, from [row] of the ticket's rows on.
typedef StripReader = void Function(int row, Uint32List pixels);

/// The strips of one image, on their way to whoever asks for them.
final class _Delivery {
  _Delivery(this.missing);

  /// How many rows are still to come.
  int missing;

  /// The strips that came before anybody asked.
  final List<(int, Uint32List)> early = [];
  void keep(int row, Uint32List pixels) => early.add((row, pixels));

  StripReader? reader;
  final Completer<void> done = Completer();
}

/// Hands the strips of images to those who ask for them.
final class RasterInbox {
  final Map<int, _Delivery> _deliveries = {};

  final Scratch<Uint8List> _memory = Scratch();

  _Delivery _delivery(RasterTicket ticket) =>
      _deliveries[ticket.id] ??= _Delivery(ticket.height);

  /// How many images are awaited, or came before anybody asked.
  int get length => _deliveries.length;

  /// Adds the [pixels] of a strip of [rows], from [row] of the ticket's rows
  /// on. Without pixels, the strip was given up.
  void add(RasterTicket ticket, int row, int rows, Uint32List? pixels) {
    final delivery = _delivery(ticket);
    delivery.missing -= rows;
    if (pixels != null) {
      final reader = delivery.reader ?? delivery.keep;
      reader(row, pixels);
    }
    if (delivery.missing == 0) delivery.done.complete();
  }

  /// Gives every strip of [ticket] to [reader] as it comes, in any order, and
  /// completes after the last one. Every ticket has to be asked for once.
  Future<void> strips(RasterTicket ticket, StripReader reader) async {
    final delivery = _delivery(ticket);
    for (final (row, pixels) in delivery.early) {
      reader(row, pixels);
    }
    delivery
      ..early.clear()
      ..reader = reader;
    await delivery.done.future;
    _deliveries.remove(ticket.id);
  }

  Uint8List _allocate(int size) {
    final known = _memory.take();
    if (known != null && known.length >= size) return known;
    return Uint8List(size);
  }

  /// Gives the RGBA pixels of [ticket] to [use] once they are all there. It may
  /// only look at them until it returns. Every ticket has to be asked for once.
  Future<T> pixels<T>(
    RasterTicket ticket,
    FutureOr<T> Function(Uint8List pixels) use,
  ) async {
    final whole = _allocate(ticket.width * ticket.height * 4);
    final target = Uint32List.sublistView(whole);
    await strips(
      ticket,
      (row, pixels) => target.setAll(row * ticket.width, pixels),
    );
    final result = use(
      Uint8List.sublistView(whole, 0, ticket.width * ticket.height * 4),
    );
    _memory.put(whole);
    return result;
  }
}
