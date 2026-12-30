import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

bool _canUploadNow = true;

/// Turns premultiplied RGBA pixels into an image without waiting, or returns
/// null where that is not possible.
ui.Image? uploadNow(Uint8List pixels, int width, int height) {
  if (!_canUploadNow) return null;
  try {
    return ui.decodeImageFromPixelsSync(
      pixels,
      width,
      height,
      ui.PixelFormat.rgba8888,
    );
  } on Object {
    // Only Impeller can. Elsewhere the engine throws a string.
    _canUploadNow = false;
    return null;
  }
}

/// Turns premultiplied RGBA pixels into an image.
FutureOr<ui.Image> upload(Uint8List pixels, int width, int height) {
  final image = uploadNow(pixels, width, height);
  if (image != null) return image;
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// Decodes a JPEG file of [width] by [height] pixels at [eighths] of that.
///
/// JPEG files can be decoded at any eighth of their size for a fraction of the
/// work, but only at exactly those sizes: any other is resized afterwards.
Future<ui.Image> decodeFile(
  Uint8List bytes,
  int width,
  int height,
  int eighths,
) async {
  final pixels = width * height * eighths * eighths / 64;
  if (pixels < _largeImage) return _decode(bytes, width, height, eighths);
  // Side by side, large images only hold each other up. The one that is
  // needed first was asked for first.
  final before = _lastLarge;
  final turn = Completer<void>();
  _lastLarge = turn.future;
  await before;
  try {
    return await _decode(bytes, width, height, eighths);
  } finally {
    turn.complete();
  }
}

const double _largeImage = 1.5e6;
Future<void> _lastLarge = Future.value();

Future<ui.Image> _decode(
  Uint8List bytes,
  int width,
  int height,
  int eighths,
) async {
  // Closes the buffer itself.
  final codec = await ui.instantiateImageCodecFromBuffer(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    targetWidth: (width * eighths / 8).ceil(),
    targetHeight: (height * eighths / 8).ceil(),
  );
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}
