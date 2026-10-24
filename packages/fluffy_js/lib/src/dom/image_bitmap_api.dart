import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/image_data_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Straight (not premultiplied) RGBA bytes of an image a host decoded.
final class ImageBitmapPixels {
  const ImageBitmapPixels(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

/// An `ImageBitmap`: an immutable bitmap that a canvas can draw.
final class ImageBitmapObject extends JsObject {
  ImageBitmapObject(super.proto, this.width, this.height, this.rgba);

  final int width;
  final int height;

  /// Straight RGBA, `null` once the bitmap is closed.
  Uint8List? rgba;

  bool get closed => rgba == null;

  @override
  String get className => 'ImageBitmap';
}

/// Reads the pixels of a source the engine cannot see into: an element, a
/// canvas, a Blob of encoded image bytes. May answer later.
typedef ImageBitmapReader =
    Future<ImageBitmapPixels?>? Function(Object? source);

/// `ImageBitmap` and `createImageBitmap`.
final class ImageBitmapApi {
  ImageBitmapApi(this.ctx, this.imageData, this.runLater);

  final DomContext ctx;
  final ImageDataApi imageData;
  final void Function(void Function() action) runLater;

  /// The host's reader for sources other than `ImageData` and `ImageBitmap`.
  ImageBitmapReader? reader;

  Interpreter get vm => ctx.vm;

  late final JsObject proto;

  /// A bitmap over [rgba], for hosts that produce one themselves.
  ImageBitmapObject make(int width, int height, Uint8List rgba) =>
      ImageBitmapObject(proto, width, height, rgba);

  void install() {
    proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    ImageBitmapObject self(Object? value) {
      if (value is ImageBitmapObject) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.defineConstructor(
      'ImageBitmap',
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.accessor(proto, 'width', (thisValue, _) {
      final bitmap = self(thisValue);
      return switch (bitmap.closed) {
        true => 0,
        false => bitmap.width,
      };
    });
    vm.accessor(proto, 'height', (thisValue, _) {
      final bitmap = self(thisValue);
      return switch (bitmap.closed) {
        true => 0,
        false => bitmap.height,
      };
    });
    vm.method(proto, 'close', (thisValue, _) {
      self(thisValue).rgba = null;
      return undefined;
    });
    proto.put('@@toStringTag', 'ImageBitmap');
    vm.method(vm.globalObject, 'createImageBitmap', _create, arity: 1);
    vm.globalObject.nonEnumerable = {
      ...?vm.globalObject.nonEnumerable,
      'createImageBitmap',
    };
  }

  double _number(Object? value) => vm.toNumber(value).toDouble();

  Object? _create(Object? thisValue, List<Object?> args) {
    final promise = vm.newPromise();
    void reject(String name, String message) =>
        vm.rejectPromise(promise, _domError(name, message));
    try {
      final source = argAt(args, 0);
      var index = 1;
      double? sx;
      double? sy;
      double? sw;
      double? sh;
      if (args.length >= 5 && args[1] is! JsObject) {
        sx = _number(args[1]);
        sy = _number(args[2]);
        sw = _number(args[3]);
        sh = _number(args[4]);
        index = 5;
      }
      final options = argAt(args, index);
      final settings = _Settings.read(vm, options);
      if (sw == 0 || sh == 0) {
        reject(
          'IndexSizeError',
          "Failed to execute 'createImageBitmap' on 'Window': The crop rect width or height is 0.",
        );
        return promise;
      }
      void finish(ImageBitmapPixels pixels) {
        final bitmap = _transform(pixels, sx, sy, sw, sh, settings);
        vm.resolvePromise(promise, bitmap);
      }

      switch (source) {
        case final ImageDataObject data:
          finish(
            ImageBitmapPixels(
              data.width,
              data.height,
              Uint8List.fromList(data.bytes),
            ),
          );
        case final ImageBitmapObject bitmap:
          final bytes = bitmap.rgba;
          if (bytes == null) {
            reject(
              'InvalidStateError',
              "Failed to execute 'createImageBitmap' on 'Window': The image source is detached.",
            );
            return promise;
          }
          finish(
            ImageBitmapPixels(
              bitmap.width,
              bitmap.height,
              Uint8List.fromList(bytes),
            ),
          );
        default:
          final read = reader;
          final pending = switch (read) {
            final ImageBitmapReader function => function(source),
            null => null,
          };
          if (pending == null) {
            reject(
              'TypeError',
              "Failed to execute 'createImageBitmap' on 'Window': The provided value is not of type '(Blob or HTMLCanvasElement or HTMLImageElement or ImageBitmap or ImageData or OffscreenCanvas)'.",
            );
            return promise;
          }
          pending.then(
            (pixels) => runLater(() {
              if (pixels == null) {
                reject(
                  'InvalidStateError',
                  "Failed to execute 'createImageBitmap' on 'Window': The source image could not be decoded.",
                );
                return;
              }
              try {
                finish(pixels);
              } on JsThrow catch (thrown) {
                vm.rejectPromise(promise, thrown.value);
              }
            }),
            onError: (Object error) => runLater(
              () => reject(
                'InvalidStateError',
                "Failed to execute 'createImageBitmap' on 'Window': The source image could not be decoded.",
              ),
            ),
          );
      }
    } on JsThrow catch (thrown) {
      vm.rejectPromise(promise, thrown.value);
    }
    return promise;
  }

  Object? _domError(String name, String message) {
    final factory = vm.domErrorFactory;
    if (factory == null || name == 'TypeError') {
      return vm.makeError(name, message);
    }
    return factory(name, message);
  }

  /// Crops, resizes and flips [pixels] into a new bitmap.
  ImageBitmapObject _transform(
    ImageBitmapPixels pixels,
    double? cropX,
    double? cropY,
    double? cropWidth,
    double? cropHeight,
    _Settings settings,
  ) {
    var left = (cropX ?? 0).floor();
    var top = (cropY ?? 0).floor();
    var width = (cropWidth ?? pixels.width).floor();
    var height = (cropHeight ?? pixels.height).floor();
    var flipX = false;
    var flipYFromCrop = false;
    if (width < 0) {
      left += width;
      width = -width;
      flipX = true;
    }
    if (height < 0) {
      top += height;
      height = -height;
      flipYFromCrop = true;
    }
    var outWidth = width;
    var outHeight = height;
    final wantedWidth = settings.resizeWidth;
    final wantedHeight = settings.resizeHeight;
    if (wantedWidth != null && wantedHeight != null) {
      outWidth = wantedWidth;
      outHeight = wantedHeight;
    } else if (wantedWidth != null) {
      outWidth = wantedWidth;
      outHeight = math.max(1, (height * wantedWidth / width).round());
    } else if (wantedHeight != null) {
      outHeight = wantedHeight;
      outWidth = math.max(1, (width * wantedHeight / height).round());
    }
    if (outWidth * outHeight * 4 > 0x1FFFFFFF) {
      vm.throwError('RangeError', 'The bitmap is too large');
    }
    final out = Uint8List(outWidth * outHeight * 4);
    final flipY = settings.flipY != flipYFromCrop;
    final smooth = settings.quality != 'pixelated';
    final scaleX = width / outWidth;
    final scaleY = height / outHeight;
    final source = pixels.rgba;
    // The four channels of the source pixel at (x, y); outside is clear.
    int channel(int x, int y, int c) {
      if (x < 0 || y < 0 || x >= pixels.width || y >= pixels.height) return 0;
      return source[(y * pixels.width + x) * 4 + c];
    }

    for (var y = 0; y < outHeight; y++) {
      final row = switch (flipY) {
        true => outHeight - 1 - y,
        false => y,
      };
      for (var x = 0; x < outWidth; x++) {
        final column = switch (flipX) {
          true => outWidth - 1 - x,
          false => x,
        };
        final at = (y * outWidth + x) * 4;
        final fx = left + (column + 0.5) * scaleX - 0.5;
        final fy = top + (row + 0.5) * scaleY - 0.5;
        if (!smooth || (scaleX == 1 && scaleY == 1)) {
          final px = left + (column * scaleX).floor();
          final py = top + (row * scaleY).floor();
          for (var c = 0; c < 4; c++) {
            out[at + c] = channel(px, py, c);
          }
          continue;
        }
        final x0 = fx.floor();
        final y0 = fy.floor();
        final tx = fx - x0;
        final ty = fy - y0;
        for (var c = 0; c < 4; c++) {
          final value =
              channel(x0, y0, c) * (1 - tx) * (1 - ty) +
              channel(x0 + 1, y0, c) * tx * (1 - ty) +
              channel(x0, y0 + 1, c) * (1 - tx) * ty +
              channel(x0 + 1, y0 + 1, c) * tx * ty;
          out[at + c] = value.round().clamp(0, 255);
        }
      }
    }
    return make(outWidth, outHeight, out);
  }
}

final class _Settings {
  const _Settings(
    this.resizeWidth,
    this.resizeHeight,
    this.quality,
    this.flipY,
  );

  final int? resizeWidth;
  final int? resizeHeight;
  final String quality;
  final bool flipY;

  static _Settings read(Interpreter vm, Object? options) {
    if (options is! JsObject) return const _Settings(null, null, 'low', false);
    int? size(String name) {
      final value = vm.getProp(options, name);
      if (isNullish(value)) return null;
      final number = vm.toNumber(value).toDouble();
      if (number.isNaN || number <= 0) {
        vm.throwError(
          'InvalidStateError',
          "Failed to execute 'createImageBitmap' on 'Window': The resize width or height is 0.",
        );
      }
      return number.round();
    }

    final quality = vm.getProp(options, 'resizeQuality');
    final orientation = vm.getProp(options, 'imageOrientation');
    return _Settings(
      size('resizeWidth'),
      size('resizeHeight'),
      switch (quality) {
        final String text => text,
        _ => 'low',
      },
      orientation == 'flipY',
    );
  }
}
