import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:lumide_html_preview/src/canvas/canvas_objects.dart';
import 'package:lumide_html_preview/src/canvas/canvas_path_api.dart';

/// The `ImageData` class: RGBA bytes in a `Uint8ClampedArray`.
final class ImageDataClass {
  ImageDataClass(this.vm);

  final Interpreter vm;
  late final JsObject proto;

  void install() {
    proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    ImageDataObject self(Object? thisValue) {
      if (thisValue is ImageDataObject) return thisValue;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(proto, 'width', (thisValue, _) => self(thisValue).width);
    vm.accessor(proto, 'height', (thisValue, _) => self(thisValue).height);
    vm.accessor(proto, 'data', (thisValue, _) => self(thisValue).data);
    vm.accessor(proto, 'colorSpace', (thisValue, _) => 'srgb');
    vm.defineConstructor(
      'ImageData',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'ImageData': Please use the 'new' operator.",
      ),
      (args, target) {
        final shape = vm.prototypeFor(target, proto);
        final first = argOf(args, 0);
        if (first is JsTypedArray) return _fromArray(first, args, shape);
        final width = _size(numberOf(vm, args, 0), 'width');
        final height = _size(numberOf(vm, args, 1), 'height');
        return blank(width, height, shape);
      },
      arity: 2,
    );
  }

  int _size(double value, String what) {
    if (value.isFinite && value >= 1) return value.truncate();
    vm.throwError(
      'IndexSizeError',
      "Failed to construct 'ImageData': The source $what is zero or not a number.",
    );
  }

  ImageDataObject _fromArray(
    JsTypedArray array,
    List<Object?> args,
    JsObject shape,
  ) {
    if (array.kind != TypedKind.uint8Clamped) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'ImageData': The input data is not a Uint8ClampedArray.",
      );
    }
    if (array.length % 4 != 0) {
      vm.throwError(
        'InvalidStateError',
        "Failed to construct 'ImageData': The input data length is not a multiple of 4.",
      );
    }
    final width = _size(numberOf(vm, args, 1), 'width');
    final pixelCount = array.length ~/ 4;
    if (pixelCount % width != 0) {
      vm.throwError(
        'IndexSizeError',
        "Failed to construct 'ImageData': The input data length is not a multiple of (4 * width).",
      );
    }
    final height = pixelCount ~/ width;
    if (args.length > 2 && numberOf(vm, args, 2) != height) {
      vm.throwError(
        'IndexSizeError',
        "Failed to construct 'ImageData': The input data length is not equal to (4 * width * height).",
      );
    }
    return ImageDataObject(shape, width, height, array);
  }

  /// A transparent black image of [width] by [height].
  ImageDataObject blank(int width, int height, [JsObject? shape]) {
    if (width * height * 4 > 0x7FFFFFFF ~/ 4) {
      vm.throwError('RangeError', 'Image data is too large');
    }
    final data = vm.construct(vm.globalObject.lookup('Uint8ClampedArray'), [
      width * height * 4,
    ]);
    if (data is! JsTypedArray) {
      vm.throwError('TypeError', 'Uint8ClampedArray is not available');
    }
    return ImageDataObject(shape ?? proto, width, height, data);
  }

  /// An image holding [rgba], straight (not premultiplied) bytes.
  ImageDataObject fromBytes(Uint8List rgba, int width, int height) {
    final image = blank(width, height);
    image.bytes.setAll(0, rgba);
    return image;
  }
}
