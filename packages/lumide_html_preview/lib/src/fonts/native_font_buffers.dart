import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';

/// Faces read into memory of the C library, freed the moment the text
/// engine has copied them: a face read into the Dart heap stays beside the
/// engine's copy until a collection, which during a page's first layout
/// adds the face's size, 10 MB for the color emoji font and 17 MB for a
/// CJK face, to the peak.
final class NativeFontBuffers implements FontBuffers {
  NativeFontBuffers._(this._allocate, this._release);

  /// The buffers of this platform's C library, or `null` where it is not
  /// at hand, which reads faces into the Dart heap.
  static NativeFontBuffers? forPlatform() {
    if (!Platform.isLinux && !Platform.isMacOS) return null;
    try {
      final library = DynamicLibrary.process();
      return NativeFontBuffers._(
        library.lookupFunction<
          Pointer<Uint8> Function(IntPtr),
          Pointer<Uint8> Function(int)
        >('malloc'),
        library.lookupFunction<
          Void Function(Pointer<Uint8>),
          void Function(Pointer<Uint8>)
        >('free'),
      );
    } on ArgumentError {
      return null;
    }
  }

  final Pointer<Uint8> Function(int length) _allocate;
  final void Function(Pointer<Uint8> pointer) _release;
  final Map<Uint8List, Pointer<Uint8>> _held = Map.identity();

  /// How many buffers are given out and not handed back.
  int get held => _held.length;

  @override
  Uint8List? allocate(int length) {
    if (length <= 0) return null;
    final pointer = _allocate(length);
    if (pointer == nullptr) return null;
    final buffer = pointer.asTypedList(length);
    _held[buffer] = pointer;
    return buffer;
  }

  @override
  void release(Uint8List buffer) {
    if (_held.remove(buffer) case final pointer?) _release(pointer);
  }
}
