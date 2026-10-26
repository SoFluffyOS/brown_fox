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

  @override
  String? readText(String path) {
    final buffer = buffers[path];
    if (buffer != null) return buffer;
    final file = File(path);
    if (!file.existsSync()) return null;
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
      cleaned = Uri.parse(cleaned).path;
    }
    cleaned = Uri.decodeFull(cleaned);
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
