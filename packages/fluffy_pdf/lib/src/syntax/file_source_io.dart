import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/syntax/source.dart';

/// Opens the file at [path].
PdfSource openFileSource(String path) {
  final file = File(path).openSync();
  try {
    final length = file.lengthSync();
    if (length > _wholeFileLimit) return FileSource._(file, length);
    final bytes = file.readSync(length);
    file.closeSync();
    return MemorySource(bytes);
  } on Object {
    file.closeSync();
    rethrow;
  }
}

/// Reading a small file at once costs less than finding its parts.
const int _wholeFileLimit = 1 << 20;
const int _chunkSize = 1 << 17;
const int _maxChunks = 8;

final class _Chunk {
  _Chunk(this.start, this.bytes);

  final int start;
  final Uint8List bytes;

  int get end => start + bytes.length;
}

/// A file on disk of which only the parts in use are in memory.
final class FileSource implements PdfSource {
  FileSource._(this._file, this.length);

  final RandomAccessFile _file;
  final List<_Chunk> _chunks = [];

  @override
  final int length;

  @override
  Uint8List read(int start, int end) {
    final from = start.clamp(0, length);
    final to = end.clamp(from, length);
    if (from == to) return Uint8List(0);
    for (var i = _chunks.length - 1; i >= 0; i--) {
      final chunk = _chunks[i];
      if (chunk.start <= from && chunk.end >= to) {
        if (i != _chunks.length - 1) {
          _chunks
            ..removeAt(i)
            ..add(chunk);
        }
        return Uint8List.sublistView(
          chunk.bytes,
          from - chunk.start,
          to - chunk.start,
        );
      }
    }
    if (to - from >= _chunkSize) {
      _file.setPositionSync(from);
      return _file.readSync(to - from);
    }
    final chunkEnd = (from + _chunkSize).clamp(0, length);
    // Near the end of the file, reach back: that is where the index is.
    final chunkStart = (chunkEnd - _chunkSize).clamp(0, from);
    _file.setPositionSync(chunkStart);
    final chunk = _Chunk(chunkStart, _file.readSync(chunkEnd - chunkStart));
    if (_chunks.length == _maxChunks) _chunks.removeAt(0);
    _chunks.add(chunk);
    return Uint8List.sublistView(
      chunk.bytes,
      from - chunkStart,
      to - chunkStart,
    );
  }

  @override
  void require(int start, int end) {}

  @override
  void forget() => _chunks.clear();

  @override
  void close() {
    _chunks.clear();
    _file.closeSync();
  }
}
