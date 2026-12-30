import 'dart:typed_data';

/// The bytes of a file, read as they are needed.
abstract interface class PdfSource {
  int get length;

  /// The bytes from [start] up to [end], both kept inside the file. The
  /// result can be a view of a shared buffer: do not write to it.
  Uint8List read(int start, int end);

  /// Throws if the bytes from [start] up to [end] are not there yet.
  void require(int start, int end);

  /// Reads everything anew, because the file has grown.
  void forget();

  void close();
}

/// A file that is in memory already.
final class MemorySource implements PdfSource {
  MemorySource(this.bytes);

  final Uint8List bytes;

  @override
  int get length => bytes.length;

  @override
  Uint8List read(int start, int end) => Uint8List.sublistView(
    bytes,
    start.clamp(0, bytes.length),
    end.clamp(start.clamp(0, bytes.length), bytes.length),
  );

  @override
  void require(int start, int end) {}

  @override
  void forget() {}

  @override
  void close() {}
}
