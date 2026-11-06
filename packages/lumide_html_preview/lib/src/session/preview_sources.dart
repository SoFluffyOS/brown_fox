import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Where a preview reads the files its page refers to: live text of open
/// editor tabs first, then the disk. Paths are absolute.
abstract interface class PreviewSources {
  /// The text of [path], preferring an unsaved editor buffer, or `null`.
  String? readText(String path);

  /// The bytes of [path], or `null`.
  Uint8List? readBytes(String path);
}

/// [PreviewSources] over the file system with an overlay of unsaved buffers.
final class FileSystemSources implements PreviewSources {
  FileSystemSources({Map<String, String>? buffers}) : buffers = buffers ?? {};

  /// Unsaved editor text by absolute path; takes precedence over the disk.
  final Map<String, String> buffers;

  /// Texts read from disk by path, with the file's state when read. Each
  /// edit of a previewed page loads it again, and every sheet and script it
  /// names was read and decoded again, then hashed and compared again by
  /// the caches that know it, a text of megabytes for github.com: a file
  /// that did not change gives the same text back.
  final Map<String, ({FileStat stat, String text})> _read = {};

  /// Files whose text [_read] keeps at most.
  static const keptTexts = 256;

  @override
  String? readText(String path) {
    final buffer = buffers[path];
    if (buffer != null) return buffer;
    final file = File(path);
    final stat = file.statSync();
    if (stat.type == FileSystemEntityType.notFound) return null;
    if (_read[path] case (
      stat: final known,
      text: final text,
    ) when _same(known, stat)) {
      return text;
    }
    final text = _readFile(file);
    if (text == null) return null;
    if (_read.length >= keptTexts) _read.clear();
    _read[path] = (stat: stat, text: text);
    return text;
  }

  static bool _same(FileStat a, FileStat b) =>
      a.modified == b.modified && a.changed == b.changed && a.size == b.size;

  static String? _readFile(File file) {
    try {
      return file.readAsStringSync();
    } on FileSystemException {
      return null;
    } on FormatException {
      return utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    }
  }

  @override
  Uint8List? readBytes(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      return file.readAsBytesSync();
    } on FileSystemException {
      return null;
    }
  }
}

/// Turns the references in a page into absolute paths.
final class PathResolver {
  const PathResolver(this.entryPath);

  /// The absolute path of the HTML file being previewed.
  final String entryPath;

  String get directory => p.dirname(entryPath);

  /// Whether [reference] points at something the preview could read from
  /// disk, as opposed to the network or a data URI.
  bool isLocal(String reference) {
    final lower = reference.toLowerCase();
    if (lower.startsWith('data:') ||
        lower.startsWith('http:') ||
        lower.startsWith('https:') ||
        lower.startsWith('//')) {
      return false;
    }
    return !lower.startsWith('javascript:') &&
        !lower.startsWith('mailto:') &&
        !lower.startsWith('#');
  }

  /// The absolute path [reference] names, relative to [from] or the entry
  /// file's directory. Query strings and fragments are dropped.
  String resolve(String reference, {String? from}) {
    var cleaned = reference;
    final cut = cleaned.indexOf(RegExp(r'[?#]'));
    if (cut >= 0) cleaned = cleaned.substring(0, cut);
    if (cleaned.startsWith('file://')) {
      // A host in the address leaves no local path to convert, only the
      // path part, which is decoded below like any other reference.
      cleaned = Uri.tryParse(cleaned)?.path ?? cleaned.substring(7);
    }
    cleaned = utf8.decode(percentDecodeBytes(cleaned), allowMalformed: true);
    if (p.isAbsolute(cleaned)) {
      if (cleaned.startsWith('/') && !File(cleaned).existsSync()) {
        return p.normalize(p.join(directory, cleaned.substring(1)));
      }
      return p.normalize(cleaned);
    }
    final base = switch (from) {
      final String file => p.dirname(file),
      null => directory,
    };
    return p.normalize(p.join(base, cleaned));
  }
}

/// The UTF-8 bytes of [text] with each `%XX` escape replaced by its byte.
///
/// A `%` that starts no escape stays as it is, as in a browser's URL parser,
/// instead of failing the whole address.
Uint8List percentDecodeBytes(String text) {
  final source = utf8.encode(text);
  final bytes = BytesBuilder(copy: false);
  var start = 0;
  for (var i = 0; i + 2 < source.length; i++) {
    if (source[i] != 0x25) continue;
    final high = _hexValue(source[i + 1]);
    final low = _hexValue(source[i + 2]);
    if (high < 0 || low < 0) continue;
    bytes
      ..add(Uint8List.sublistView(source, start, i))
      ..addByte(high * 16 + low);
    start = i + 3;
    i += 2;
  }
  if (start == 0) return source;
  bytes.add(Uint8List.sublistView(source, start));
  return bytes.takeBytes();
}

int _hexValue(int code) {
  if (code >= 0x30 && code <= 0x39) return code - 0x30;
  final lower = code | 0x20;
  if (lower >= 0x61 && lower <= 0x66) return lower - 0x61 + 10;
  return -1;
}
