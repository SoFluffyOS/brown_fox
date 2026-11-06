import 'dart:typed_data';

/// A font file read a piece at a time, so that one face of a big font
/// collection is read without the rest of the file.
abstract interface class FontFile {
  /// The file's size in bytes.
  int get length;

  /// Reads the file's bytes from [offset] into [target] from [start] to
  /// [end]; whether all of them were read.
  bool readInto(int offset, Uint8List target, int start, int end);

  /// Lets go of the file.
  void close();
}

/// A font file already in memory.
final class BytesFontFile implements FontFile {
  BytesFontFile(this.bytes);

  final Uint8List bytes;

  @override
  int get length => bytes.length;

  @override
  bool readInto(int offset, Uint8List target, int start, int end) {
    final available = offset >= 0 && offset + end - start <= bytes.length;
    if (!available) return false;
    target.setRange(start, end, bytes, offset);
    return true;
  }

  @override
  void close() {}
}
