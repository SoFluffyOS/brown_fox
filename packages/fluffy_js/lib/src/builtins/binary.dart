import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Moving bytes between Dart and `ArrayBuffer` and `Uint8Array` objects.
extension BinaryData on Interpreter {
  JsObject _prototypeOf(String constructor) {
    final function = globalObject.lookup(constructor);
    if (function is JsObject) {
      final proto = function.lookup('prototype');
      if (proto is JsObject) return proto;
    }
    return objectProto;
  }

  /// An `ArrayBuffer` that holds [bytes] without copying them.
  JsArrayBuffer newArrayBuffer(Uint8List bytes) =>
      JsArrayBuffer(_prototypeOf('ArrayBuffer'), bytes);

  /// A `Uint8Array` over [bytes].
  JsTypedArray newUint8Array(Uint8List bytes) => JsTypedArray(
    _prototypeOf('Uint8Array'),
    TypedKind.uint8,
    newArrayBuffer(bytes),
    0,
    bytes.length,
  );

  /// The bytes behind an `ArrayBuffer`, typed array or `DataView`, or `null`.
  Uint8List? bytesOfBinary(Object? value) {
    switch (value) {
      case final JsArrayBuffer buffer:
        return buffer.data;
      case final JsTypedArray array:
        return array.buffer.data.buffer.asUint8List(
          array.buffer.data.offsetInBytes + array.byteOffset,
          array.byteLength,
        );
      case final JsDataView view:
        return view.buffer.data.buffer.asUint8List(
          view.buffer.data.offsetInBytes + view.byteOffset,
          view.byteLength,
        );
    }
    return null;
  }
}
