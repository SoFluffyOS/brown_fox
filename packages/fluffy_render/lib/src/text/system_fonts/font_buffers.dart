import 'dart:typed_data';

/// Where a face is read for the text engine: memory a host can hand back
/// the moment the engine has its copy, rather than the Dart heap, which
/// keeps a face of 10 to 18 MB until a collection comes round.
abstract interface class FontBuffers {
  /// A buffer of [length] bytes, or `null` when there is no such memory.
  Uint8List? allocate(int length);

  /// Hands back [buffer], when [allocate] gave it; nothing reads it after.
  void release(Uint8List buffer);
}
