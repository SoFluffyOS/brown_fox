import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `ImageData`: a width, a height and straight RGBA bytes.
final class ImageDataObject extends JsObject {
  ImageDataObject(super.proto, this.width, this.height, this.data);

  final int width;
  final int height;
  final JsTypedArray data;

  @override
  String get className => 'ImageData';

  /// The bytes of [data], in place.
  Uint8List get bytes => data.buffer.data.buffer.asUint8List(
    data.buffer.data.offsetInBytes + data.byteOffset,
    data.byteLength,
  );
}

/// The `ImageData` class, which scripts use on their own and which a canvas
/// host reads and fills.
final class ImageDataApi {
  ImageDataApi(this.vm);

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
    vm.accessor(proto, 'colorSpace', (_, _) => 'srgb');
    vm.defineConstructor(
      'ImageData',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'ImageData': Please use the 'new' operator.",
      ),
      (args, target) {
        final shape = vm.prototypeFor(target, proto);
        final first = argAt(args, 0);
        if (first is JsTypedArray) return _fromArray(first, args, shape);
        final width = _size(_number(args, 0), 'width');
        final height = _size(_number(args, 1), 'height');
        return blank(width, height, shape);
      },
      arity: 2,
    );
  }

  double _number(List<Object?> args, int index) {
    if (index >= args.length) return double.nan;
    return vm.toNumber(args[index]).toDouble();
  }

  int _size(double value, String what) {
    if (value.isFinite && value >= 1) return value.truncate();
    vm.throwDomError(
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
      vm.throwDomError(
        'InvalidStateError',
        "Failed to construct 'ImageData': The input data length is not a multiple of 4.",
      );
    }
    final width = _size(_number(args, 1), 'width');
    final pixelCount = array.length ~/ 4;
    if (pixelCount % width != 0) {
      vm.throwDomError(
        'IndexSizeError',
        "Failed to construct 'ImageData': The input data length is not a multiple of (4 * width).",
      );
    }
    final height = pixelCount ~/ width;
    if (args.length > 2 && args[2] is num && _number(args, 2) != height) {
      vm.throwDomError(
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
