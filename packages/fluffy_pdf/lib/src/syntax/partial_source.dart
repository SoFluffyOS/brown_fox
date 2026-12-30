import 'dart:typed_data';

import 'package:fluffy_pdf/src/syntax/ranges.dart';
import 'package:fluffy_pdf/src/syntax/source.dart';

/// Thrown when a part of a file is read that is still being downloaded.
final class MissingBytes implements Exception {
  const MissingBytes(this.part, this.start, this.end);

  /// Which download it is of.
  final int part;
  final int start;
  final int end;
}

/// A file that is not all there yet.
final class PartialSource implements PdfSource {
  PartialSource(this.part, this._file, this._there);

  final int part;
  final PdfSource _file;

  /// What was downloaded so far. It grows from outside.
  final Ranges _there;
  bool _isClosed = false;

  @override
  int get length => _file.length;

  @override
  Uint8List read(int start, int end) {
    final from = start.clamp(0, length);
    final to = end.clamp(from, length);
    require(from, to);
    return _file.read(from, to);
  }

  @override
  void require(int start, int end) {
    final gap = _there.gap(start, end);
    if (gap != null) throw MissingBytes(part, gap.$1, gap.$2);
  }

  @override
  void forget() => _file.forget();

  /// Closed with the document or with the download, whichever ends first.
  @override
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    _file.close();
  }
}
