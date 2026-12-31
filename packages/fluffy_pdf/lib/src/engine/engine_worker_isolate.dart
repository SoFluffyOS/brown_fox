import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/raster/raster_inbox.dart';
import 'package:fluffy_pdf/src/raster/raster_pool.dart';

/// Answers calls in an isolate of its own, one after the other.
final class EngineWorker {
  EngineWorker() {
    _replies.handler = _receive;
    _pixels.handler = (Object? message) {
      if (message is! RasterPart) return;
      rasters.add(
        message.ticket,
        message.row,
        message.rows,
        message.pixels,
      );
    };
    unawaited(
      Isolate.spawn(
        _run,
        (_replies.sendPort, _pixels.sendPort),
        debugName: 'fluffy_pdf',
      ).then((_) {}, onError: _fail),
    );
  }

  /// Where the images of heavy pages arrive.
  final RasterInbox rasters = RasterInbox();

  final RawReceivePort _replies = RawReceivePort()..keepIsolateAlive = false;
  final RawReceivePort _pixels = RawReceivePort()..keepIsolateAlive = false;
  final Map<int, Completer<Object?>> _pending = {};
  final List<(int, EngineCall)> _early = [];
  SendPort? _calls;
  int _nextId = 0;

  /// The calls that may not be wanted any more when it is their turn.
  final Queue<(EngineCall, bool Function(), Completer<Object?>)> _waiting =
      Queue();

  /// The one of them that the engine works on.
  int? _current;

  /// Has [call] answered. Those with [isWanted] go one at a time, and are
  /// answered with null if they are no longer wanted when it is their turn.
  Future<Object?> call(EngineCall call, {bool Function()? isWanted}) {
    final completer = Completer<Object?>();
    if (isWanted == null) {
      _send(call, completer);
    } else {
      _waiting.add((call, isWanted, completer));
      _sendNext();
    }
    return completer.future;
  }

  int _send(EngineCall call, Completer<Object?> completer) {
    final id = _nextId++;
    _pending[id] = completer;
    final port = _calls;
    if (port == null) {
      _early.add((id, call));
    } else {
      port.send((id, call));
    }
    return id;
  }

  void _sendNext() {
    while (_current == null && _waiting.isNotEmpty) {
      final (call, isWanted, completer) = _waiting.removeFirst();
      if (isWanted()) {
        _current = _send(call, completer);
      } else {
        completer.complete();
      }
    }
  }

  void _answered(int id) {
    if (id != _current) return;
    _current = null;
    _sendNext();
  }

  void _fail(Object error, StackTrace stack) {
    final waiting = [for (final (_, _, completer) in _waiting) completer];
    for (final completer in [..._pending.values, ...waiting]) {
      completer.completeError(error, stack);
    }
    _pending.clear();
    _waiting.clear();
    _current = null;
  }

  void _receive(Object? message) {
    switch (message) {
      case final SendPort port:
        _calls = port;
        _early.forEach(port.send);
        _early.clear();
      case (final int id, final Object? value, null, null):
        _pending.remove(id)?.complete(value);
        _answered(id);
      case (final int id, _, final Object error, final String stack):
        _pending.remove(id)?.completeError(error, StackTrace.fromString(stack));
        _answered(id);
    }
  }

  static void _run((SendPort, SendPort) ports) {
    final (replies, pixels) = ports;
    final host = EngineHost(RasterPool(pixels));
    final calls = RawReceivePort();
    calls.handler = (Object? message) {
      if (message is! (int, EngineCall)) return;
      final (id, call) = message;
      try {
        replies.send((id, host.answer(call), null, null));
      } on PdfException catch (error, stack) {
        replies.send((id, null, error, stack.toString()));
      } on Object catch (error, stack) {
        replies.send((
          id,
          null,
          PdfException(PdfError.invalid, error.toString()),
          stack.toString(),
        ));
      }
    };
    replies.send(calls.sendPort);
  }
}
