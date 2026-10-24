import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The argument at [index], or `undefined`.
Object? argAt(List<Object?> args, int index) {
  if (index < args.length) return args[index];
  return undefined;
}

bool isNullish(Object? value) => value == null || identical(value, undefined);

extension BuiltinHelpers on Interpreter {
  /// Defines a global constructor with its prototype wired up.
  NativeFunction defineConstructor(
    String name,
    JsObject prototype,
    NativeCall call,
    NativeConstruct construct, {
    int arity = 0,
  }) {
    final constructor = makeNative(
      name,
      call,
      arity: arity,
      construct: construct,
    );
    constructor.put('prototype', prototype);
    constructor.nonEnumerable = {'prototype'};
    prototype.put('constructor', constructor);
    globalObject.put(name, constructor);
    return constructor;
  }

  /// The prototype `new.target` asks for, or [fallback].
  JsObject prototypeFor(JsObject newTarget, JsObject fallback) {
    final value = getProp(newTarget, 'prototype');
    if (value is JsObject) return value;
    return fallback;
  }

  JsArray arrayOf(Iterable<Object?> items) => newArray(items.toList());

  /// Converts an array-like or iterable [value] to a Dart list.
  List<Object?> listFrom(Object? value) {
    if (value is JsArray) return value.values;
    if (value is String) return value.split('').toList();
    if (value is JsObject) {
      final length = getProp(value, 'length');
      if (length is num) {
        return [
          for (var index = 0; index < length; index++) getElem(value, index),
        ];
      }
    }
    return const [];
  }

  /// Resolves a relative index like `slice` and `at` use.
  int relativeIndex(Object? value, int length, int fallback) {
    if (identical(value, undefined)) return fallback;
    final number = toInteger(value);
    if (number < 0) {
      final shifted = length + number;
      if (shifted < 0) return 0;
      return shifted;
    }
    if (number > length) return length;
    return number;
  }

  /// An iterator object over [items], with `next` and `Symbol.iterator`, as
  /// `values()`, `keys()` and `entries()` return.
  JsObject listIterator(List<Object?> items) {
    final iterator = JsObject(iteratorProto);
    var position = 0;
    method(iterator, 'next', (_, _) {
      final result = newObject();
      if (position >= items.length) {
        result
          ..put('value', undefined)
          ..put('done', true);
      } else {
        result
          ..put('value', items[position++])
          ..put('done', false);
      }
      return result;
    });
    method(iterator, '@@iterator', (thisValue, _) => thisValue);
    iterator.nonEnumerable = {'next', '@@iterator'};
    return iterator;
  }
}
