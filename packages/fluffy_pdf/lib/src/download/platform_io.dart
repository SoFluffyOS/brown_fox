import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/download/web_reply.dart';

/// Asks servers for files.
final class WebClient {
  final HttpClient _client = HttpClient();

  Future<WebReply> get(Uri url, Map<String, String> headers) async {
    final request = await _client.getUrl(url);
    headers.forEach(request.headers.set);
    final response = await request.close();
    return WebReply(
      status: response.statusCode,
      header: (name) => response.headers[name]?.firstOrNull,
      isPlain:
          response.compressionState ==
          HttpClientResponseCompressionState.notCompressed,
      body: response.map(
        (chunk) => switch (chunk) {
          final Uint8List bytes => bytes,
          _ => Uint8List.fromList(chunk),
        },
      ),
    );
  }

  void close() => _client.close(force: true);
}

/// The file that a download goes into, so that a large document never has to
/// fit into memory.
final class DownloadStore {
  DownloadStore._(this._part, this._file, this._folder, this._keptAt);

  final File _part;
  final RandomAccessFile _file;

  /// The folder that was made for it, or null if the file is to be kept.
  final Directory? _folder;
  final String? _keptAt;
  Future<void> _last = Future.value();
  bool _isClosed = false;

  static bool isKept(String path) => File(path).existsSync();

  /// Makes room for [total] bytes, or for any number if that is 0.
  static Future<DownloadStore> open(int total, String? keptAt) async {
    Directory? folder;
    final File part;
    if (keptAt == null) {
      folder = await Directory.systemTemp.createTemp('fluffy_pdf');
      part = File('${folder.path}/document.pdf');
    } else {
      // Under another name until it is complete, and not under the one that
      // another download of it may be using.
      final now = DateTime.now().microsecondsSinceEpoch;
      part = File('$keptAt.$now.part');
      await part.parent.create(recursive: true);
    }
    final file = await part.open(mode: FileMode.write);
    if (total > 0) await file.truncate(total);
    return DownloadStore._(part, file, folder, keptAt);
  }

  String? get path => switch (_isClosed) {
    true => _keptAt ?? _part.path,
    false => _part.path,
  };

  Uint8List? get bytes => null;

  Future<void> write(int at, Uint8List bytes) =>
      _last = _write(_last, at, bytes);

  /// A file can only do one thing at a time.
  Future<void> _write(Future<void> last, int at, Uint8List bytes) async {
    try {
      await last;
    } on Object {
      // Whoever wrote that was told.
    }
    if (_isClosed) return;
    await _file.setPosition(at);
    await _file.writeFrom(bytes);
  }

  /// Puts the complete file where it belongs.
  Future<void> finish() async {
    await _close();
    final keptAt = _keptAt;
    if (keptAt == null) return;
    try {
      await _part.rename(keptAt);
    } on FileSystemException {
      // Some systems hold on to the name of an open file.
      await _part.copy(keptAt);
    }
  }

  Future<void> _close() async {
    if (_isClosed) return;
    try {
      await _last;
    } finally {
      _isClosed = true;
      await _file.close();
    }
  }

  /// Removes the file, unless it was finished and is to be kept.
  Future<void> discard() async {
    try {
      await _close();
    } on FileSystemException {
      // It goes anyway.
    }
    try {
      final folder = _folder;
      if (folder != null) {
        await folder.delete(recursive: true);
      } else if (_part.existsSync()) {
        await _part.delete();
      }
    } on FileSystemException {
      // The system clears its folder for temporary files by itself.
    }
  }
}
