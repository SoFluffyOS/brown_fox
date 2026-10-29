import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/bigint.dart';
import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The raw bytes behind typed arrays and `DataView`.
final class JsArrayBuffer extends JsObject {
  JsArrayBuffer(super.proto, this.data);

  Uint8List data;

  @override
  String get className => 'ArrayBuffer';
}

/// The element types of typed arrays.
enum TypedKind {
  int8('Int8Array', 1),
  uint8('Uint8Array', 1),
  uint8Clamped('Uint8ClampedArray', 1),
  int16('Int16Array', 2),
  uint16('Uint16Array', 2),
  int32('Int32Array', 4),
  uint32('Uint32Array', 4),
  float32('Float32Array', 4),
  float64('Float64Array', 8),
  bigInt64('BigInt64Array', 8),
  bigUint64('BigUint64Array', 8);

  const TypedKind(this.jsName, this.size);

  final String jsName;
  final int size;

  bool get isFloat => this == float32 || this == float64;

  /// Whether elements are BigInts rather than numbers.
  bool get isBig => this == bigInt64 || this == bigUint64;
}

/// A typed array: a window of [length] elements onto an [JsArrayBuffer].
final class JsTypedArray extends JsObject {
  JsTypedArray(
    super.proto,
    this.kind,
    this.buffer,
    this.byteOffset,
    this.length,
  ) : view = _viewOf(kind, buffer, byteOffset, length) {
    propShape = Shape.exotic;
  }

  final TypedKind kind;
  final JsArrayBuffer buffer;
  final int byteOffset;
  final int length;

  /// The elements, as a native typed list over the same bytes.
  final List<num> view;

  static List<num> _viewOf(
    TypedKind kind,
    JsArrayBuffer buffer,
    int byteOffset,
    int length,
  ) {
    final bytes = buffer.data.buffer;
    final start = buffer.data.offsetInBytes + byteOffset;
    return switch (kind) {
      TypedKind.int8 => bytes.asInt8List(start, length),
      TypedKind.uint8 => bytes.asUint8List(start, length),
      TypedKind.uint8Clamped => bytes.asUint8ClampedList(start, length),
      TypedKind.int16 => bytes.asInt16List(start, length),
      TypedKind.uint16 => bytes.asUint16List(start, length),
      TypedKind.int32 => bytes.asInt32List(start, length),
      TypedKind.uint32 => bytes.asUint32List(start, length),
      TypedKind.float32 => bytes.asFloat32List(start, length),
      TypedKind.float64 => bytes.asFloat64List(start, length),
      TypedKind.bigInt64 => bytes.asInt64List(start, length),
      TypedKind.bigUint64 => bytes.asUint64List(start, length),
    };
  }

  /// Element [index] as a JavaScript value: a number, or a BigInt for the
  /// 64-bit integer kinds, whose native lists hold plain `int`s.
  Object get(int index) {
    final value = view[index];
    return switch (kind) {
      TypedKind.bigInt64 => BigInt.from(value),
      TypedKind.bigUint64 => BigInt.from(value).toUnsigned(64),
      _ => value,
    };
  }

  /// Every element as a JavaScript value.
  List<Object> get values => [
    for (var index = 0; index < length; index++) get(index),
  ];

  int get byteLength => length * kind.size;

  @override
  String get className => kind.jsName;

  static int _index(String key) {
    if (key.isEmpty || key.length > 9) return -1;
    final first = key.codeUnitAt(0);
    if (first < 0x30 || first > 0x39) return -1;
    if (first == 0x30 && key.length > 1) return -1;
    var value = 0;
    for (var at = 0; at < key.length; at++) {
      final unit = key.codeUnitAt(at);
      if (unit < 0x30 || unit > 0x39) return -1;
      value = value * 10 + (unit - 0x30);
    }
    return value;
  }

  @override
  Object? lookup(String key) {
    final index = _index(key);
    if (index >= 0) {
      if (index < length) return get(index);
      return missing;
    }
    return super.lookup(key);
  }

  @override
  void put(String key, Object? value) {
    final index = _index(key);
    if (index >= 0) {
      if (index < length) store(index, value);
      return;
    }
    super.put(key, value);
  }

  @override
  bool hasOwn(String key) {
    final index = _index(key);
    if (index >= 0) return index < length;
    return super.hasOwn(key);
  }

  @override
  bool delete(String key) {
    final index = _index(key);
    if (index >= 0) return index >= length;
    return super.delete(key);
  }

  @override
  List<String> ownKeys() => [
    for (var index = 0; index < length; index++) '$index',
    ...super.ownKeys(),
  ];

  /// Writes element [index] from a JavaScript number.
  void store(int index, Object? value) {
    if (kind.isBig) {
      view[index] = switch (value) {
        final BigInt big => big.toSigned(64).toInt(),
        _ => 0,
      };
      return;
    }
    final number = switch (value) {
      final num n => n,
      _ => double.nan,
    };
    switch (kind) {
      case TypedKind.float32 || TypedKind.float64:
        view[index] = number.toDouble();
      case TypedKind.uint8Clamped:
        view[index] = clampByte(number);
      default:
        view[index] = wrapInteger(number);
    }
  }

  /// A JavaScript number cut down to an integer the way element writes do:
  /// NaN and infinities become 0 and large values wrap modulo 2^32, which a
  /// native typed list then wraps again to its own width.
  static int wrapInteger(num number) {
    if (number is int) return number;
    if (number.isNaN || number.isInfinite) return 0;
    final whole = number.truncateToDouble();
    if (whole.abs() < 9007199254740992) return whole.toInt();
    return (whole % 4294967296).toInt();
  }

  static int clampByte(num number) {
    if (number.isNaN || number <= 0) return 0;
    if (number >= 255) return 255;
    final floor = number.floor();
    final fraction = number - floor;
    if (fraction < 0.5) return floor;
    if (fraction > 0.5) return floor + 1;
    return switch (floor.isEven) {
      true => floor,
      false => floor + 1,
    };
  }
}

/// A `DataView` over part of a buffer.
final class JsDataView extends JsObject {
  JsDataView(super.proto, this.buffer, this.byteOffset, this.byteLength)
    : data = ByteData.view(
        buffer.data.buffer,
        buffer.data.offsetInBytes + byteOffset,
        byteLength,
      );

  final JsArrayBuffer buffer;
  final int byteOffset;
  final int byteLength;
  final ByteData data;

  @override
  String get className => 'DataView';
}

extension TypedArrayBuiltins on Interpreter {
  void installTypedArrays() {
    final bufferProto = JsObject(objectProto);
    final viewProto = JsObject(objectProto);
    final typedProto = JsObject(objectProto);
    final protos = <TypedKind, JsObject>{};

    JsArrayBuffer newBuffer(int length, [JsObject? proto]) {
      // Charged before the bytes exist: eight bytes are one unit.
      charge(length >> 3);
      return JsArrayBuffer(proto ?? bufferProto, Uint8List(length));
    }

    JsArrayBuffer asBuffer(Object? value) {
      if (value is JsArrayBuffer) return value;
      throwError('TypeError', 'Receiver is not an ArrayBuffer');
    }

    int checkedLength(Object? value, String what) {
      final number = switch (value) {
        final num n => n,
        _ when identical(value, undefined) => 0,
        _ => toNumber(value),
      };
      if (number.isNaN) return 0;
      if (number < 0 || number > 0x7FFFFFFF) {
        throwError('RangeError', 'Invalid $what length');
      }
      return number.toInt();
    }

    // ───── ArrayBuffer ─────
    final bufferConstructor = defineConstructor(
      'ArrayBuffer',
      bufferProto,
      (_, _) => throwError(
        'TypeError',
        "Constructor ArrayBuffer requires 'new'",
      ),
      (args, target) => newBuffer(
        checkedLength(argAt(args, 0), 'array buffer'),
        prototypeFor(target, bufferProto),
      ),
      arity: 1,
    );
    method(
      bufferConstructor,
      'isView',
      (_, args) =>
          argAt(args, 0) is JsTypedArray || argAt(args, 0) is JsDataView,
      arity: 1,
    );
    accessor(
      bufferProto,
      'byteLength',
      (thisValue, _) => asBuffer(thisValue).data.length,
    );
    method(bufferProto, 'slice', (thisValue, args) {
      final source = asBuffer(thisValue);
      final length = source.data.length;
      final start = relativeIndex(argAt(args, 0), length, 0);
      final end = relativeIndex(argAt(args, 1), length, length);
      final copy = newBuffer(math.max(0, end - start));
      if (end > start) copy.data.setRange(0, end - start, source.data, start);
      return copy;
    }, arity: 2);
    bufferProto.put('@@toStringTag', 'ArrayBuffer');

    // ───── typed arrays ─────
    JsTypedArray make(TypedKind kind, int length, [JsObject? proto]) =>
        JsTypedArray(
          proto ?? protos[kind]!,
          kind,
          newBuffer(length * kind.size),
          0,
          length,
        );

    /// What `array` stores for [value]: a number, or a BigInt for a BigInt
    /// array, which refuses numbers.
    Object coerce(JsTypedArray array, Object? value) =>
        switch (array.kind.isBig) {
          true => toBigIntStrict(value),
          false => toNumber(value),
        };

    Never mixed() => throwError(
      'TypeError',
      'Cannot mix BigInt and other types, use explicit conversions',
    );

    String show(Object? element) => switch (element) {
      final BigInt big => big.toString(),
      final num number => numberToString(number),
      _ => toStringValue(element),
    };

    JsTypedArray fromList(TypedKind kind, List<Object?> values) {
      final array = make(kind, values.length);
      for (var index = 0; index < values.length; index++) {
        array.store(index, coerce(array, values[index]));
      }
      return array;
    }

    JsTypedArray typed(Object? value) {
      if (value is JsTypedArray) return value;
      throwError('TypeError', 'this is not a typed array.');
    }

    JsTypedArray construct(
      TypedKind kind,
      List<Object?> args,
      JsObject newTarget,
    ) {
      final proto = prototypeFor(newTarget, protos[kind]!);
      final first = argAt(args, 0);
      if (first is JsArrayBuffer) {
        final offset = checkedLength(argAt(args, 1), 'offset');
        if (offset % kind.size != 0) {
          throwError(
            'RangeError',
            'start offset of ${kind.jsName} should be a multiple of ${kind.size}',
          );
        }
        final available = first.data.length - offset;
        if (available < 0) {
          throwError(
            'RangeError',
            'Start offset $offset is outside the bounds of the buffer',
          );
        }
        int length;
        if (identical(argAt(args, 2), undefined)) {
          if (available % kind.size != 0) {
            throwError(
              'RangeError',
              'byte length of ${kind.jsName} should be a multiple of ${kind.size}',
            );
          }
          length = available ~/ kind.size;
        } else {
          length = checkedLength(argAt(args, 2), 'typed array');
          if (length * kind.size > available) {
            throwError('RangeError', 'Invalid typed array length: $length');
          }
        }
        return JsTypedArray(proto, kind, first, offset, length);
      }
      if (first is JsTypedArray) {
        if (first.kind.isBig != kind.isBig) mixed();
        final copy = make(kind, first.length, proto);
        for (var index = 0; index < first.length; index++) {
          switch (kind.isBig) {
            case true:
              copy.view[index] = first.view[index];
            case false:
              copy.store(index, first.view[index]);
          }
        }
        return copy;
      }
      if (first is JsObject) {
        final items = switch (first) {
          JsArray() || JsSet() || JsMap() => listFromIterable(first),
          _ when first.lookup('@@iterator') is JsFunction => _iterate(first),
          _ => List<Object?>.of(listFrom(first)),
        };
        final copy = make(kind, items.length, proto);
        for (var index = 0; index < items.length; index++) {
          copy.store(index, coerce(copy, items[index]));
        }
        return copy;
      }
      return make(kind, checkedLength(first, 'typed array'), proto);
    }

    fillOnFirstUse([typedProto], () {
      // %TypedArray% prototype members, shared by every kind.
      accessor(typedProto, 'length', (thisValue, _) => typed(thisValue).length);
      accessor(
        typedProto,
        'byteLength',
        (thisValue, _) => typed(thisValue).byteLength,
      );
      accessor(
        typedProto,
        'byteOffset',
        (thisValue, _) => typed(thisValue).byteOffset,
      );
      accessor(typedProto, 'buffer', (thisValue, _) => typed(thisValue).buffer);
      accessor(
        typedProto,
        '@@toStringTag',
        (thisValue, _) => switch (thisValue) {
          final JsTypedArray array => array.kind.jsName,
          _ => undefined,
        },
      );

      JsTypedArray like(JsTypedArray source, List<Object?> values) =>
          fromList(source.kind, values);

      method(typedProto, 'set', (thisValue, args) {
        final target = typed(thisValue);
        final source = argAt(args, 0);
        final offset = checkedLength(argAt(args, 1), 'offset');
        final values = switch (source) {
          final JsTypedArray array => switch (array.kind.isBig ==
              target.kind.isBig) {
            true => List<Object?>.of(array.values),
            false => mixed(),
          },
          _ => List<Object?>.of(listFrom(source)),
        };
        if (offset + values.length > target.length) {
          throwError('RangeError', 'offset is out of bounds');
        }
        for (var index = 0; index < values.length; index++) {
          target.store(offset + index, coerce(target, values[index]));
        }
        return undefined;
      }, arity: 1);
      method(typedProto, 'subarray', (thisValue, args) {
        final source = typed(thisValue);
        final start = relativeIndex(argAt(args, 0), source.length, 0);
        final end = relativeIndex(argAt(args, 1), source.length, source.length);
        final count = math.max(0, end - start);
        return JsTypedArray(
          protos[source.kind]!,
          source.kind,
          source.buffer,
          source.byteOffset + start * source.kind.size,
          count,
        );
      }, arity: 2);
      method(typedProto, 'slice', (thisValue, args) {
        final source = typed(thisValue);
        final start = relativeIndex(argAt(args, 0), source.length, 0);
        final end = relativeIndex(argAt(args, 1), source.length, source.length);
        final count = math.max(0, end - start);
        final copy = make(source.kind, count);
        for (var index = 0; index < count; index++) {
          copy.view[index] = source.view[start + index];
        }
        return copy;
      }, arity: 2);
      method(typedProto, 'fill', (thisValue, args) {
        final array = typed(thisValue);
        final value = coerce(array, argAt(args, 0));
        final start = relativeIndex(argAt(args, 1), array.length, 0);
        final end = relativeIndex(argAt(args, 2), array.length, array.length);
        for (var index = start; index < end; index++) {
          array.store(index, value);
        }
        return array;
      }, arity: 1);
      method(typedProto, 'copyWithin', (thisValue, args) {
        final array = typed(thisValue);
        final target = relativeIndex(argAt(args, 0), array.length, 0);
        final start = relativeIndex(argAt(args, 1), array.length, 0);
        final end = relativeIndex(argAt(args, 2), array.length, array.length);
        final count = end - start < array.length - target
            ? end - start
            : array.length - target;
        if (count > 0) {
          final copy = List<num>.of(array.view.sublist(start, start + count));
          for (var index = 0; index < count; index++) {
            array.view[target + index] = copy[index];
          }
        }
        return array;
      }, arity: 2);
      method(typedProto, 'reverse', (thisValue, _) {
        final array = typed(thisValue);
        final copy = List<num>.of(array.view);
        for (var index = 0; index < copy.length; index++) {
          array.view[index] = copy[copy.length - 1 - index];
        }
        return array;
      });
      int compareNumbers(num a, num b) {
        if (a.isNaN || b.isNaN) {
          return switch ((a.isNaN, b.isNaN)) {
            (true, true) => 0,
            (true, false) => 1,
            _ => -1,
          };
        }
        if (a < b) return -1;
        if (a > b) return 1;
        if (a == 0 && b == 0 && a.isNegative != b.isNegative) {
          return switch (a.isNegative) {
            true => -1,
            false => 1,
          };
        }
        return 0;
      }

      int compareElements(Object a, Object b) => switch ((a, b)) {
        (final BigInt left, final BigInt right) => left.compareTo(right),
        (final num left, final num right) => compareNumbers(left, right),
        _ => 0,
      };

      List<Object> sortedCopy(JsTypedArray array, Object? comparator) {
        final copy = array.values;
        if (comparator is JsFunction) {
          copy.sort((a, b) {
            final result = toNumber(call2(comparator, undefined, a, b));
            if (result.isNaN) return 0;
            return result.sign.toInt();
          });
        } else {
          copy.sort(compareElements);
        }
        return copy;
      }

      method(typedProto, 'sort', (thisValue, args) {
        final array = typed(thisValue);
        final sorted = sortedCopy(array, argAt(args, 0));
        for (var index = 0; index < sorted.length; index++) {
          array.store(index, sorted[index]);
        }
        return array;
      }, arity: 1);
      method(typedProto, 'toSorted', (thisValue, args) {
        final array = typed(thisValue);
        return fromList(array.kind, sortedCopy(array, argAt(args, 0)));
      }, arity: 1);
      method(typedProto, 'toReversed', (thisValue, _) {
        final array = typed(thisValue);
        return fromList(array.kind, array.values.reversed.toList());
      });
      method(typedProto, 'with', (thisValue, args) {
        final array = typed(thisValue);
        var index = toInteger(argAt(args, 0));
        if (index < 0) index += array.length;
        if (index < 0 || index >= array.length) {
          throwError('RangeError', 'Invalid typed array index');
        }
        final copy = fromList(array.kind, array.values);
        copy.store(index, coerce(copy, argAt(args, 1)));
        return copy;
      }, arity: 2);
      method(typedProto, 'at', (thisValue, args) {
        final array = typed(thisValue);
        var index = toInteger(argAt(args, 0));
        if (index < 0) index += array.length;
        if (index < 0 || index >= array.length) return undefined;
        return array.get(index);
      }, arity: 1);
      bool sameElement(Object element, Object? needle) => switch ((
        element,
        needle,
      )) {
        (final num left, final num right) => left == right,
        (final BigInt left, final BigInt right) => left == right,
        _ => false,
      };
      method(typedProto, 'indexOf', (thisValue, args) {
        final array = typed(thisValue);
        final needle = argAt(args, 0);
        for (
          var index = relativeIndex(argAt(args, 1), array.length, 0);
          index < array.length;
          index++
        ) {
          if (sameElement(array.get(index), needle)) return index;
        }
        return -1;
      }, arity: 1);
      method(typedProto, 'lastIndexOf', (thisValue, args) {
        final array = typed(thisValue);
        final needle = argAt(args, 0);
        for (var index = array.length - 1; index >= 0; index--) {
          if (sameElement(array.get(index), needle)) return index;
        }
        return -1;
      }, arity: 1);
      method(typedProto, 'includes', (thisValue, args) {
        final array = typed(thisValue);
        final needle = argAt(args, 0);
        for (final item in array.values) {
          final nan =
              item is num && item.isNaN && needle is num && needle.isNaN;
          if (nan || sameElement(item, needle)) return true;
        }
        return false;
      }, arity: 1);
      method(typedProto, 'join', (thisValue, args) {
        final array = typed(thisValue);
        final separator = switch (argAt(args, 0)) {
          final Object? v when identical(v, undefined) => ',',
          final v => toStringValue(v),
        };
        return array.values.map(show).join(separator);
      }, arity: 1);
      method(typedProto, 'toString', (thisValue, _) {
        return typed(thisValue).values.map(show).join(',');
      });
      method(typedProto, 'toLocaleString', (thisValue, _) {
        return typed(thisValue).values.map(show).join(',');
      });

      JsFunction callback(Object? value) {
        if (value is JsFunction) return value;
        throwError('TypeError', '${describe(value)} is not a function');
      }

      void each(
        String name,
        Object? Function(
          JsTypedArray array,
          JsFunction function,
          Object? thisArg,
        )
        body,
      ) {
        method(typedProto, name, (thisValue, args) {
          return body(
            typed(thisValue),
            callback(argAt(args, 0)),
            argAt(args, 1),
          );
        }, arity: 1);
      }

      each('forEach', (array, function, thisArg) {
        for (var index = 0; index < array.length; index++) {
          call3(function, thisArg, array.get(index), index, array);
        }
        return undefined;
      });
      each('map', (array, function, thisArg) {
        final result = make(array.kind, array.length);
        for (var index = 0; index < array.length; index++) {
          result.store(
            index,
            coerce(
              result,
              call3(function, thisArg, array.get(index), index, array),
            ),
          );
        }
        return result;
      });
      each('filter', (array, function, thisArg) {
        final kept = <Object?>[];
        for (var index = 0; index < array.length; index++) {
          final item = array.get(index);
          if (toBoolean(call3(function, thisArg, item, index, array))) {
            kept.add(item);
          }
        }
        return like(array, kept);
      });
      each('find', (array, function, thisArg) {
        for (var index = 0; index < array.length; index++) {
          final item = array.get(index);
          if (toBoolean(call3(function, thisArg, item, index, array))) {
            return item;
          }
        }
        return undefined;
      });
      each('findIndex', (array, function, thisArg) {
        for (var index = 0; index < array.length; index++) {
          if (toBoolean(
            call3(function, thisArg, array.get(index), index, array),
          )) {
            return index;
          }
        }
        return -1;
      });
      each('findLast', (array, function, thisArg) {
        for (var index = array.length - 1; index >= 0; index--) {
          final item = array.get(index);
          if (toBoolean(call3(function, thisArg, item, index, array))) {
            return item;
          }
        }
        return undefined;
      });
      each('findLastIndex', (array, function, thisArg) {
        for (var index = array.length - 1; index >= 0; index--) {
          if (toBoolean(
            call3(function, thisArg, array.get(index), index, array),
          )) {
            return index;
          }
        }
        return -1;
      });
      each('every', (array, function, thisArg) {
        for (var index = 0; index < array.length; index++) {
          if (!toBoolean(
            call3(function, thisArg, array.get(index), index, array),
          )) {
            return false;
          }
        }
        return true;
      });
      each('some', (array, function, thisArg) {
        for (var index = 0; index < array.length; index++) {
          if (toBoolean(
            call3(function, thisArg, array.get(index), index, array),
          )) {
            return true;
          }
        }
        return false;
      });
      Object? reduce(JsTypedArray array, List<Object?> args, bool fromEnd) {
        final function = callback(argAt(args, 0));
        var index = switch (fromEnd) {
          true => array.length - 1,
          false => 0,
        };
        final step = switch (fromEnd) {
          true => -1,
          false => 1,
        };
        Object? accumulator;
        if (args.length > 1) {
          accumulator = args[1];
        } else {
          if (array.length == 0) {
            throwError(
              'TypeError',
              'Reduce of empty array with no initial value',
            );
          }
          accumulator = array.get(index);
          index += step;
        }
        for (; index >= 0 && index < array.length; index += step) {
          accumulator = call4(
            function,
            undefined,
            accumulator,
            array.get(index),
            index,
            array,
          );
        }
        return accumulator;
      }

      method(
        typedProto,
        'reduce',
        (thisValue, args) => reduce(typed(thisValue), args, false),
        arity: 1,
      );
      method(
        typedProto,
        'reduceRight',
        (thisValue, args) => reduce(typed(thisValue), args, true),
        arity: 1,
      );

      method(
        typedProto,
        'values',
        (thisValue, _) =>
            listIterator(List<Object?>.of(typed(thisValue).values)),
      );
      alias(typedProto, '@@iterator', 'values');
      method(
        typedProto,
        'keys',
        (thisValue, _) =>
            listIterator([for (var i = 0; i < typed(thisValue).length; i++) i]),
      );
      method(typedProto, 'entries', (thisValue, _) {
        final array = typed(thisValue);
        return listIterator([
          for (var i = 0; i < array.length; i++) newArray([i, array.get(i)]),
        ]);
      });
      afterFill(
        typedProto,
        () => typedProto.nonEnumerable = typedProto.rawKeys.toSet(),
      );
    });

    for (final kind in TypedKind.values) {
      final proto = JsObject(typedProto)..hidesFromEnumeration = true;
      protos[kind] = proto;
      final constructor = defineConstructor(
        kind.jsName,
        proto,
        (_, _) => throwError(
          'TypeError',
          "Constructor ${kind.jsName} requires 'new'",
        ),
        (args, target) => construct(kind, args, target),
        arity: 3,
      );
      constructor.put('BYTES_PER_ELEMENT', kind.size);
      proto.put('BYTES_PER_ELEMENT', kind.size);
      method(constructor, 'from', (_, args) {
        final source = argAt(args, 0);
        final mapper = argAt(args, 1);
        var items = switch (source) {
          final JsTypedArray array => List<Object?>.of(array.values),
          final JsObject object
              when object.lookup('@@iterator') is JsFunction =>
            _iterate(object),
          final String text => text.runes.map(String.fromCharCode).toList(),
          _ => List<Object?>.of(listFrom(source)),
        };
        if (mapper is JsFunction) {
          items = [
            for (var index = 0; index < items.length; index++)
              call2(mapper, undefined, items[index], index),
          ];
        }
        return fromList(kind, items);
      }, arity: 1);
      method(constructor, 'of', (_, args) => fromList(kind, args));
    }

    // ───── DataView ─────
    final dataViewConstructor = defineConstructor(
      'DataView',
      viewProto,
      (_, _) => throwError('TypeError', "Constructor DataView requires 'new'"),
      (args, target) {
        final buffer = argAt(args, 0);
        if (buffer is! JsArrayBuffer) {
          throwError(
            'TypeError',
            'First argument to DataView constructor must be an ArrayBuffer',
          );
        }
        final offset = checkedLength(argAt(args, 1), 'offset');
        if (offset > buffer.data.length) {
          throwError(
            'RangeError',
            'Start offset $offset is outside the bounds of the buffer',
          );
        }
        final length = switch (identical(argAt(args, 2), undefined)) {
          true => buffer.data.length - offset,
          false => checkedLength(argAt(args, 2), 'DataView'),
        };
        if (offset + length > buffer.data.length) {
          throwError('RangeError', 'Invalid DataView length $length');
        }
        return JsDataView(
          prototypeFor(target, viewProto),
          buffer,
          offset,
          length,
        );
      },
      arity: 1,
    );
    dataViewConstructor.nonEnumerable = {...?dataViewConstructor.nonEnumerable};
    fillOnFirstUse([viewProto], () {
      JsDataView view(Object? value) {
        if (value is JsDataView) return value;
        throwError('TypeError', 'Receiver is not a DataView');
      }

      accessor(viewProto, 'buffer', (thisValue, _) => view(thisValue).buffer);
      accessor(
        viewProto,
        'byteLength',
        (thisValue, _) => view(thisValue).byteLength,
      );
      accessor(
        viewProto,
        'byteOffset',
        (thisValue, _) => view(thisValue).byteOffset,
      );
      viewProto.put('@@toStringTag', 'DataView');

      void accessorPair(
        String name,
        int size,
        Object? Function(ByteData data, int at, bool little) read,
        void Function(ByteData data, int at, num value, bool little) write,
      ) {
        method(viewProto, 'get$name', (thisValue, args) {
          final target = view(thisValue);
          final at = checkedLength(argAt(args, 0), 'offset');
          if (at + size > target.byteLength) {
            throwError(
              'RangeError',
              'Offset is outside the bounds of the DataView',
            );
          }
          return read(target.data, at, toBoolean(argAt(args, 1)));
        }, arity: 1);
        method(viewProto, 'set$name', (thisValue, args) {
          final target = view(thisValue);
          final at = checkedLength(argAt(args, 0), 'offset');
          if (at + size > target.byteLength) {
            throwError(
              'RangeError',
              'Offset is outside the bounds of the DataView',
            );
          }
          write(
            target.data,
            at,
            toNumber(argAt(args, 1)),
            toBoolean(argAt(args, 2)),
          );
          return undefined;
        }, arity: 2);
      }

      Endian order(bool little) => switch (little) {
        true => Endian.little,
        false => Endian.big,
      };
      accessorPair(
        'Int8',
        1,
        (d, at, _) => d.getInt8(at),
        (d, at, v, _) => d.setInt8(at, JsTypedArray.wrapInteger(v)),
      );
      accessorPair(
        'Uint8',
        1,
        (d, at, _) => d.getUint8(at),
        (d, at, v, _) => d.setUint8(at, JsTypedArray.wrapInteger(v)),
      );
      accessorPair(
        'Int16',
        2,
        (d, at, l) => d.getInt16(at, order(l)),
        (d, at, v, l) => d.setInt16(at, JsTypedArray.wrapInteger(v), order(l)),
      );
      accessorPair(
        'Uint16',
        2,
        (d, at, l) => d.getUint16(at, order(l)),
        (d, at, v, l) => d.setUint16(at, JsTypedArray.wrapInteger(v), order(l)),
      );
      accessorPair(
        'Int32',
        4,
        (d, at, l) => d.getInt32(at, order(l)),
        (d, at, v, l) => d.setInt32(at, JsTypedArray.wrapInteger(v), order(l)),
      );
      accessorPair(
        'Uint32',
        4,
        (d, at, l) => d.getUint32(at, order(l)),
        (d, at, v, l) => d.setUint32(at, JsTypedArray.wrapInteger(v), order(l)),
      );
      accessorPair(
        'Float32',
        4,
        (d, at, l) => d.getFloat32(at, order(l)),
        (d, at, v, l) => d.setFloat32(at, v.toDouble(), order(l)),
      );
      accessorPair(
        'Float64',
        8,
        (d, at, l) => d.getFloat64(at, order(l)),
        (d, at, v, l) => d.setFloat64(at, v.toDouble(), order(l)),
      );

      void bigPair(String name, {required bool signed}) {
        method(viewProto, 'get$name', (thisValue, args) {
          final target = view(thisValue);
          final at = checkedLength(argAt(args, 0), 'offset');
          if (at + 8 > target.byteLength) {
            throwError(
              'RangeError',
              'Offset is outside the bounds of the DataView',
            );
          }
          final little = order(toBoolean(argAt(args, 1)));
          return switch (signed) {
            true => BigInt.from(target.data.getInt64(at, little)),
            false => BigInt.from(
              target.data.getUint64(at, little),
            ).toUnsigned(64),
          };
        }, arity: 1);
        method(viewProto, 'set$name', (thisValue, args) {
          final target = view(thisValue);
          final at = checkedLength(argAt(args, 0), 'offset');
          final value = toBigIntStrict(argAt(args, 1));
          if (at + 8 > target.byteLength) {
            throwError(
              'RangeError',
              'Offset is outside the bounds of the DataView',
            );
          }
          final little = order(toBoolean(argAt(args, 2)));
          final bits = value.toSigned(64).toInt();
          switch (signed) {
            case true:
              target.data.setInt64(at, bits, little);
            case false:
              target.data.setUint64(at, bits, little);
          }
          return undefined;
        }, arity: 2);
      }

      bigPair('BigInt64', signed: true);
      bigPair('BigUint64', signed: false);
    });

    _installTextCodecs();
  }

  /// Every value [source] iterates, through its `Symbol.iterator`.
  List<Object?> _iterate(JsObject source) {
    final iterator = callFunction(
      source.lookup('@@iterator'),
      source,
      const [],
    );
    final items = <Object?>[];
    if (iterator is! JsObject) return items;
    final next = getProp(iterator, 'next');
    while (true) {
      final step = callFunction(next, iterator, const []);
      if (step is! JsObject || toBoolean(getProp(step, 'done'))) return items;
      items.add(getProp(step, 'value'));
    }
  }

  // ───────────── TextEncoder and TextDecoder ─────────────

  void _installTextCodecs() {
    final encoderProto = JsObject(objectProto);
    defineConstructor(
      'TextEncoder',
      encoderProto,
      (_, _) =>
          throwError('TypeError', "Constructor TextEncoder requires 'new'"),
      (_, target) => JsObject(prototypeFor(target, encoderProto)),
    );
    accessor(encoderProto, 'encoding', (_, _) => 'utf-8');
    JsTypedArray bytesOf(List<int> data) {
      final buffer = JsArrayBuffer(
        getProp(globalObject.lookup('ArrayBuffer'), 'prototype') as JsObject,
        Uint8List.fromList(data),
      );
      return JsTypedArray(
        getProp(globalObject.lookup('Uint8Array'), 'prototype') as JsObject,
        TypedKind.uint8,
        buffer,
        0,
        data.length,
      );
    }

    method(encoderProto, 'encode', (_, args) {
      final text = switch (argAt(args, 0)) {
        final Object? v when identical(v, undefined) => '',
        final v => toStringValue(v),
      };
      return bytesOf(utf8.encode(text));
    });
    method(encoderProto, 'encodeInto', (_, args) {
      final text = toStringValue(argAt(args, 0));
      final target = argAt(args, 1);
      final result = newObject();
      if (target is! JsTypedArray) {
        throwError('TypeError', 'encodeInto needs a Uint8Array');
      }
      var read = 0;
      var written = 0;
      for (final rune in text.runes) {
        final bytes = utf8.encode(String.fromCharCode(rune));
        if (written + bytes.length > target.length) break;
        for (final byte in bytes) {
          target.view[written++] = byte;
        }
        read += switch (rune > 0xFFFF) {
          true => 2,
          false => 1,
        };
      }
      result
        ..put('read', read)
        ..put('written', written);
      return result;
    }, arity: 2);

    final decoderProto = JsObject(objectProto);
    defineConstructor(
      'TextDecoder',
      decoderProto,
      (_, _) =>
          throwError('TypeError', "Constructor TextDecoder requires 'new'"),
      (args, target) {
        final label = switch (argAt(args, 0)) {
          final Object? v when identical(v, undefined) => 'utf-8',
          final v => toStringValue(v).trim().toLowerCase(),
        };
        const known = {
          'utf-8': 'utf-8',
          'utf8': 'utf-8',
          'unicode-1-1-utf-8': 'utf-8',
          'utf-16le': 'utf-16le',
          'utf-16': 'utf-16le',
          'ucs-2': 'utf-16le',
          'latin1': 'latin1',
          'iso-8859-1': 'latin1',
          'ascii': 'latin1',
          'us-ascii': 'latin1',
          'windows-1252': 'latin1',
        };
        final encoding = known[label];
        if (encoding == null) {
          throwError(
            'RangeError',
            "The encoding label provided ('$label') is invalid.",
          );
        }
        final decoder = JsObject(prototypeFor(target, decoderProto));
        decoder.put('\u0000encoding', encoding);
        final options = argAt(args, 1);
        decoder.put(
          '\u0000fatal',
          options is JsObject && toBoolean(getProp(options, 'fatal')),
        );
        decoder.put(
          '\u0000ignoreBOM',
          options is JsObject && toBoolean(getProp(options, 'ignoreBOM')),
        );
        return decoder;
      },
    );
    accessor(
      decoderProto,
      'encoding',
      (thisValue, _) => switch (thisValue) {
        final JsObject object => switch (object.lookup('\u0000encoding')) {
          'latin1' => 'windows-1252',
          final String name => name,
          _ => 'utf-8',
        },
        _ => 'utf-8',
      },
    );
    accessor(
      decoderProto,
      'ignoreBOM',
      (thisValue, _) => switch (thisValue) {
        final JsObject object => object.lookup('\u0000ignoreBOM') == true,
        _ => false,
      },
    );
    accessor(
      decoderProto,
      'fatal',
      (thisValue, _) => switch (thisValue) {
        final JsObject object => object.lookup('\u0000fatal') == true,
        _ => false,
      },
    );
    method(decoderProto, 'decode', (thisValue, args) {
      final source = argAt(args, 0);
      Uint8List bytes;
      switch (source) {
        case final JsTypedArray array:
          bytes = array.buffer.data.buffer.asUint8List(
            array.buffer.data.offsetInBytes + array.byteOffset,
            array.byteLength,
          );
        case final JsArrayBuffer buffer:
          bytes = buffer.data;
        case final JsDataView data:
          bytes = data.buffer.data.buffer.asUint8List(
            data.buffer.data.offsetInBytes + data.byteOffset,
            data.byteLength,
          );
        default:
          bytes = Uint8List(0);
      }
      final encoding = switch (thisValue) {
        final JsObject object => switch (object.lookup('\u0000encoding')) {
          final String name => name,
          _ => 'utf-8',
        },
        _ => 'utf-8',
      };
      final fatal =
          thisValue is JsObject && thisValue.lookup('\u0000fatal') == true;
      switch (encoding) {
        case 'utf-16le':
          return String.fromCharCodes([
            for (var at = 0; at + 1 < bytes.length; at += 2)
              bytes[at] | (bytes[at + 1] << 8),
          ]);
        case 'latin1':
          return String.fromCharCodes(bytes);
        default:
          final decoder = thisValue;
          final streaming = switch (argAt(args, 1)) {
            final JsObject options => toBoolean(getProp(options, 'stream')),
            _ => false,
          };
          var input = bytes;
          if (decoder is JsObject) {
            final held = decoder.lookup('\u0000pending');
            if (held is Uint8List && held.isNotEmpty) {
              input = Uint8List.fromList([...held, ...bytes]);
            }
            final tail = switch (streaming) {
              true => _incompleteTail(input),
              false => 0,
            };
            decoder.put(
              '\u0000pending',
              Uint8List.fromList(input.sublist(input.length - tail)),
            );
            input = Uint8List.sublistView(input, 0, input.length - tail);
          }
          var start = 0;
          final keepBom =
              decoder is JsObject && decoder.lookup('\u0000ignoreBOM') == true;
          final started =
              decoder is JsObject && decoder.lookup('\u0000started') == true;
          if (!keepBom &&
              !started &&
              input.length >= 3 &&
              input[0] == 0xEF &&
              input[1] == 0xBB &&
              input[2] == 0xBF) {
            start = 3;
          }
          if (decoder is JsObject && input.isNotEmpty) {
            decoder.put('\u0000started', streaming);
          }
          final hasBom =
              input.length >= 3 &&
              input[0] == 0xEF &&
              input[1] == 0xBB &&
              input[2] == 0xBF;
          // Dart's decoder drops a leading BOM; ignoreBOM keeps it.
          final bomText = switch (keepBom && !started && hasBom) {
            true => '\uFEFF',
            false => '',
          };
          if (bomText.isNotEmpty) start = 3;
          try {
            return bomText +
                utf8.decode(
                  Uint8List.sublistView(input, start),
                  allowMalformed: !fatal,
                );
          } on FormatException {
            throwError(
              'TypeError',
              'The encoded data was not valid for encoding utf-8',
            );
          }
      }
    });
  }
}

/// How many bytes at the end of [bytes] start a UTF-8 sequence that has not
/// arrived in full yet.
int _incompleteTail(Uint8List bytes) {
  final limit = bytes.length < 3 ? bytes.length : 3;
  for (var back = 1; back <= limit; back++) {
    final byte = bytes[bytes.length - back];
    if (byte & 0xC0 == 0x80) continue;
    final needed = switch (byte) {
      >= 0xF0 => 4,
      >= 0xE0 => 3,
      >= 0xC0 => 2,
      _ => 1,
    };
    return switch (needed > back) {
      true => back,
      false => 0,
    };
  }
  return 0;
}
