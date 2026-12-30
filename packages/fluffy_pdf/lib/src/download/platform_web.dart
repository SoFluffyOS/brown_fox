import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/download/web_reply.dart';

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url, _Options options);

@JS('AbortController')
extension type _Abort._(JSObject _) implements JSObject {
  external _Abort();
  external JSObject get signal;
  external void abort();
}

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({JSObject headers, JSObject signal});
}

extension type _Response._(JSObject _) implements JSObject {
  external int get status;
  external _Headers get headers;
  external _Stream? get body;
}

extension type _Headers._(JSObject _) implements JSObject {
  external String? get(String name);
}

extension type _Stream._(JSObject _) implements JSObject {
  external _Reader getReader();
}

extension type _Reader._(JSObject _) implements JSObject {
  external JSPromise<_Chunk> read();
  external JSPromise<JSAny?> cancel();
}

extension type _Chunk._(JSObject _) implements JSObject {
  external bool get done;
  external JSUint8Array? get value;
}

/// Asks servers for files.
final class WebClient {
  final _Abort _abort = _Abort();

  Future<WebReply> get(Uri url, Map<String, String> headers) async {
    final sent = headers.jsify() as JSObject?;
    final response = await _fetch(
      '$url'.toJS,
      _Options(headers: sent ?? JSObject(), signal: _abort.signal),
    ).toDart;
    return WebReply(
      status: response.status,
      header: (name) => response.headers.get(name),
      isPlain: response.headers.get('content-encoding') == null,
      body: _read(response.body?.getReader()),
    );
  }

  static Stream<Uint8List> _read(_Reader? reader) async* {
    if (reader == null) return;
    var isDone = false;
    try {
      while (true) {
        final chunk = await reader.read().toDart;
        isDone = chunk.done;
        if (isDone) return;
        yield chunk.value?.toDart ?? Uint8List(0);
      }
    } finally {
      if (!isDone) {
        unawaited(reader.cancel().toDart.then((_) {}, onError: (_) {}));
      }
    }
  }

  void close() => _abort.abort();
}

/// The memory that a download goes into. The browser has a cache of its own,
/// so nothing is kept.
final class DownloadStore {
  DownloadStore._(int total) : _bytes = Uint8List(total);

  Uint8List _bytes;
  int _length = 0;

  static bool isKept(String path) => false;

  static Future<DownloadStore> open(int total, String? keptAt) async =>
      DownloadStore._(total);

  String? get path => null;

  /// Stays the same while it is written if the total was known.
  Uint8List? get bytes => _bytes;

  Future<void> write(int at, Uint8List bytes) async {
    final end = at + bytes.length;
    if (end > _bytes.length) {
      _bytes = Uint8List(end * 2)..setRange(0, _length, _bytes);
    }
    _bytes.setRange(at, end, bytes);
    if (end > _length) _length = end;
  }

  Future<void> finish() async {
    if (_length < _bytes.length) {
      _bytes = Uint8List.sublistView(_bytes, 0, _length);
    }
  }

  Future<void> discard() async {}
}
