import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/live_cursor.dart';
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
    NativeCall1? call1,
  }) {
    final constructor = makeNative(
      name,
      call,
      arity: arity,
      construct: construct,
      call1: call1,
    );
    constructor.put('prototype', prototype);
    constructor.nonEnumerable = prototypeHiddenKeys;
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

  /// Every value an iterable [value] yields: arrays, strings, maps, sets and
  /// anything with `Symbol.iterator`. Empty for non-iterables.
  List<Object?> iterableToList(Object? value) {
    switch (value) {
      case final JsArray array:
        return List.of(array.values);
      case final String text:
        return text.runes.map(String.fromCharCode).toList();
      case final JsMap map:
        return [
          for (final entry in map.entries.entries)
            newArray([entry.key, entry.value]),
        ];
      case final JsSet set:
        return set.items.toList();
      case final JsObject object:
        final factory = getProp(object, '@@iterator');
        if (factory is! JsFunction) return const [];
        final iterator = callFunction(factory, object, const []);
        final next = getProp(iterator, 'next');
        if (next is! JsFunction) return const [];
        final out = <Object?>[];
        while (out.length < 1000000) {
          final step = callFunction(next, iterator, const []);
          if (toBoolean(getProp(step, 'done'))) break;
          out.add(getProp(step, 'value'));
        }
        return out;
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

  /// An iterator object whose `next` asks [step] for each value until it
  /// returns [iterationDone]. [tag] is the `Symbol.toStringTag` it reports.
  JsObject stepIterator(Object? Function() step, {required String tag}) {
    final iterator = JsObject(iteratorProto);
    var finished = false;
    method(iterator, 'next', (_, _) {
      final result = newObject();
      final value = switch (finished) {
        true => iterationDone,
        false => step(),
      };
      if (identical(value, iterationDone)) {
        finished = true;
        return result
          ..put('value', undefined)
          ..put('done', true);
      }
      return result
        ..put('value', value)
        ..put('done', false);
    });
    method(iterator, '@@iterator', (thisValue, _) => thisValue);
    iterator.put('@@toStringTag', tag);
    iterator.nonEnumerable = {'next', '@@iterator'};
    return iterator;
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
