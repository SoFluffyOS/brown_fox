import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/download/platform.dart';
import 'package:fluffy_pdf/src/syntax/ranges.dart';

/// Told how much there is so far, from 0 to 1, or null if that isn't known.
/// Returns whether to go on.
typedef DownloadProgress = bool Function(double? share);

/// Thrown when nobody wants the file any more.
final class DownloadStopped implements Exception {
  const DownloadStopped();

  @override
  String toString() => 'The document was closed.';
}

/// Someone who waits for a part of the file.
typedef _Wait = ({int start, int end, Completer<void> done});

/// Downloads a document from front to back.
///
/// If the server can send parts, a large document can be read meanwhile: what
/// is needed next is then fetched ahead of its turn.
final class DocumentDownload {
  DocumentDownload._(this._url, this._headers, this._onProgress);

  /// Smaller files are there before their parts would be.
  static const int minPartial = 2 << 20;

  /// How long a large file may take before it is opened in parts.
  static const Duration _patience = Duration(milliseconds: 400);

  /// Parts are fetched in blocks, since what is near is often needed next.
  static const int _block = 1 << 16;
  static const int _reach = 1 << 18;

  /// Larger parts wait for their turn.
  static const int _maxPart = 8 << 20;
  static const int _maxAttempts = 4;

  final Uri _url;
  final Map<String, String> _headers;
  final DownloadProgress _onProgress;
  final WebClient _client = WebClient();
  final Ranges _there = Ranges();
  final List<_Wait> _waits = [];
  final Map<int, Future<void>> _fetching = {};
  final Completer<void> _opened = Completer();
  final Completer<void> _isEnough = Completer();

  late final DownloadStore _store;
  late final Future<void> _whole;
  int _total = 0;
  int _at = 0;
  int _told = 0;

  /// What tells whether the server still has the same file, or null.
  String? _version;
  bool _canJump = false;
  bool _isStopped = false;
  bool _isComplete = false;
  Object? _error;
  void Function(int start, int end)? _onPart;

  /// Whether the whole file is there.
  bool get isComplete => _isComplete;

  String? get path => _store.path;

  Uint8List? get bytes => _store.bytes;

  /// Starts to download [url]. Returns once the file is there, or enough time
  /// has passed that it is worth to open it in parts.
  static Future<DocumentDownload> start(
    Uri url, {
    required Map<String, String> headers,
    required DownloadProgress onProgress,
    String? keptAt,
  }) async {
    final download = DocumentDownload._(url, headers, onProgress);
    try {
      await download._start(keptAt);
      return download;
    } on Object catch (error) {
      download._client.close();
      throw _asException(error);
    }
  }

  static Exception _asException(Object error) => switch (error) {
    PdfException() => error,
    DownloadStopped() => error,
    // On the web this is also how another site says that it may not be read.
    _ => PdfException(PdfError.network, 'The download failed: $error'),
  };

  Future<void> _start(String? keptAt) async {
    final reply = await _client.get(_url, _headers);
    if (reply.status != 200) {
      _drop(reply);
      throw PdfException(
        PdfError.network,
        'The server answered with ${reply.status}.',
      );
    }
    // Of a compressed answer only the compressed size is known.
    if (reply.isPlain) {
      _total = int.tryParse(reply.header('content-length') ?? '') ?? 0;
    }
    _version = _versionOf(reply);
    _canJump =
        _total >= minPartial &&
        _version != null &&
        reply.header('accept-ranges')?.trim().toLowerCase() == 'bytes';
    _store = await DownloadStore.open(_total, keptAt);
    _whole = _run(reply.body);
    if (!_canJump) {
      try {
        return await _whole;
      } on Object {
        await _store.discard();
        rethrow;
      }
    }
    // A failure is told to those who wait for a part.
    _whole.ignore();
    final timer = Timer(_patience, _goOn);
    await _isEnough.future;
    timer.cancel();
    if (_error case final DownloadStopped stopped) {
      await _store.discard();
      throw stopped;
    }
  }

  static String? _versionOf(WebReply reply) {
    final tag = reply.header('etag');
    if (tag != null && !tag.startsWith('W/')) return tag;
    return reply.header('last-modified');
  }

  static void _drop(WebReply reply) =>
      unawaited(reply.body.listen((_) {}, onError: (_) {}).cancel());

  void _goOn() {
    if (!_isEnough.isCompleted) _isEnough.complete();
  }

  Future<void> _run(Stream<Uint8List> body) async {
    try {
      await _readAll(body);
      _tell();
      // Before that, it is not opened under its first name yet.
      if (_canJump && !_opened.isCompleted) {
        _isComplete = true;
        _goOn();
        await _opened.future;
      }
      if (!_isStopped) await _store.finish();
      _isComplete = true;
      _client.close();
    } on Object catch (error) {
      _error = _asException(error);
      _goOn();
      _failWaits(_asException(error));
      rethrow;
    }
  }

  Future<void> _readAll(Stream<Uint8List> body) async {
    var next = body;
    for (var attempt = 0; ; attempt++) {
      try {
        await _read(next);
        if (_total == 0 || _at >= _total) return;
        throw const PdfException(PdfError.network, 'The download was cut off.');
      } on DownloadStopped {
        rethrow;
      } on Object {
        if (_isStopped) throw const DownloadStopped();
        if (!_canJump || attempt >= _maxAttempts) rethrow;
      }
      // It goes on from where it was cut off.
      await Future<void>.delayed(Duration(milliseconds: 250 << attempt));
      if (_isStopped) throw const DownloadStopped();
      next = _part(_at, _total);
    }
  }

  Future<void> _read(Stream<Uint8List> body) async {
    await for (final chunk in body) {
      if (_isStopped) throw const DownloadStopped();
      if (_total > 0 && _at + chunk.length > _total) {
        throw const PdfException(PdfError.network, 'The server sent too much.');
      }
      await _store.write(_at, chunk);
      _at += chunk.length;
      if (_at - _told >= _block || _waits.isNotEmpty) _tell();
      final share = switch (_total > 0) {
        true => _at / _total,
        false => null,
      };
      if (!_onProgress(share)) throw const DownloadStopped();
    }
  }

  /// The bytes from [start] up to [end], asked for on their own.
  Stream<Uint8List> _part(int start, int end) async* {
    final reply = await _client.get(_url, {
      ..._headers,
      'range': 'bytes=$start-${end - 1}',
      'accept-encoding': 'identity',
    });
    final place = reply.header('content-range');
    final isRight =
        reply.status == 206 &&
        _versionOf(reply) == _version &&
        (place == null || place.startsWith('bytes $start-'));
    if (!isRight) {
      _drop(reply);
      throw const PdfException(
        PdfError.network,
        'The server does not have this part any more.',
      );
    }
    yield* reply.body;
  }

  void _tell() {
    _add(_told, _at);
    _told = _at;
  }

  void _add(int start, int end) {
    if (start >= end) return;
    _there.add(start, end);
    _onPart?.call(start, end);
    _waits.removeWhere((wait) {
      if (_there.gap(wait.start, wait.end) != null) return false;
      wait.done.complete();
      return true;
    });
  }

  void _failWaits(Object error) {
    final waits = [..._waits];
    _waits.clear();
    for (final wait in waits) {
      wait.done.completeError(error);
    }
  }

  /// Tells [listener] every part that is there, now and from now on.
  void listen(void Function(int start, int end) listener) {
    _onPart = listener;
    for (final (start, end) in _there.parts) {
      listener(start, end);
    }
  }

  /// Returns once the bytes from [start] up to [end] are there, or the whole
  /// file if that [isUrgent] or not.
  Future<void> need(int start, int end, {required bool isUrgent}) async {
    if (!isUrgent) return _wait(0, _total);
    while (_there.gap(start, end) != null) {
      final (from, to) = _blocks(start, end);
      if (_isStopped) throw const DownloadStopped();
      if (to - from > _maxPart) {
        await _wait(from, to);
        continue;
      }
      final part = _fetching[from] ??= _fetch(
        from,
        to,
      ).whenComplete(() => _fetching.remove(from));
      if (_error != null) {
        await part;
        continue;
      }
      // Whichever is first: the part itself, or its turn.
      part.ignore();
      await _wait(from, to);
    }
  }

  /// The first missing blocks from [start] on.
  (int, int) _blocks(int start, int end) {
    final (first, _) = _there.gap(start, end) ?? (start, end);
    final from = first ~/ _block * _block;
    final to = math.min(
      _total,
      math.max((end + _block - 1) ~/ _block * _block, from + _reach),
    );
    return _there.gap(from, to) ?? (from, to);
  }

  Future<void> _fetch(int start, int end) async {
    var at = start;
    await for (final chunk in _part(start, end)) {
      if (at + chunk.length > end) break;
      await _store.write(at, chunk);
      at += chunk.length;
    }
    if (at < end) {
      throw const PdfException(PdfError.network, 'The download was cut off.');
    }
    if (!_isStopped) _add(start, end);
  }

  Future<void> _wait(int start, int end) async {
    if (_there.gap(start, end) == null) return;
    if (_isStopped) throw const DownloadStopped();
    if (_error case final error?) throw error;
    final done = Completer<void>();
    _waits.add((start: start, end: end, done: done));
    return done.future;
  }

  /// To be called once the file was opened, after which it may get its name.
  void opened() {
    if (!_opened.isCompleted) _opened.complete();
  }

  /// Ends the download, and removes the file unless it is complete and to be
  /// kept.
  Future<void> stop() async {
    _isStopped = !_isComplete || !_opened.isCompleted;
    opened();
    _client.close();
    _failWaits(const DownloadStopped());
    try {
      await _whole;
    } on Object {
      // That is what stopping does.
    }
    await _store.discard();
  }
}
