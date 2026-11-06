import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';

/// A font file on disk, read a piece at a time.
final class DiskFontFile implements FontFile {
  DiskFontFile._(this._file, this.length);

  /// Opens the font file at [path], or gives `null` when it cannot.
  static DiskFontFile? open(String path) {
    try {
      final file = File(path).openSync();
      return DiskFontFile._(file, file.lengthSync());
    } on FileSystemException {
      return null;
    }
  }

  final RandomAccessFile _file;

  @override
  final int length;

  @override
  bool readInto(int offset, Uint8List target, int start, int end) {
    try {
      _file.setPositionSync(offset);
      var at = start;
      while (at < end) {
        final read = _file.readIntoSync(target, at, end);
        if (read <= 0) return false;
        at += read;
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  void close() {
    try {
      _file.closeSync();
    } on FileSystemException {
      return;
    }
  }
}
