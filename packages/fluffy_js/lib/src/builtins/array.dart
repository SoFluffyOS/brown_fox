import 'dart:collection';
import 'dart:math' as math;

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/proxy.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/live_cursor.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension ArrayBuiltins on Interpreter {
  void installArray() {
    final constructor = defineConstructor(
      'Array',
      arrayProto,
      (_, args) => _makeArray(args, arrayProto),
      (args, target) => _makeArray(args, prototypeFor(target, arrayProto)),
      arity: 1,
    );
    method1(
      constructor,
      'isArray',
      (_, first) {
        final target = unwrapProxy(first);
        return target is JsArray && target is! JsArguments;
      },
      arity: 1,
    );
    method(
      constructor,
      'of',
      (thisValue, args) =>
          _viaReceiver(thisValue, newArray(List<Object?>.of(args))),
    );
    List<Object?> itemsOf(Object? source) {
      if (source is JsArray ||
          source is String ||
          source is JsMap ||
          source is JsSet ||
          (source is JsObject && source.lookup('@@iterator') is JsFunction)) {
        return _spreadInto(source, <Object?>[]);
      }
      if (source is JsObject) return List<Object?>.of(listFrom(source));
      return <Object?>[];
    }

    arrayConstructor = constructor;
    arrayFromItems = itemsOf;
    method(constructor, 'from', (thisValue, args) {
      final mapper = argAt(args, 1);
      var items = itemsOf(argAt(args, 0));
      if (mapper is JsFunction) {
        final thisArg = argAt(args, 2);
        items = [
          for (var index = 0; index < items.length; index++)
            call2(mapper, thisArg, items[index], index),
        ];
      }
      return _viaReceiver(thisValue, newArray(items));
    }, arity: 1);
    if (constructor.lookup('from') case final NativeFunction from) {
      from.loopKind = LoopKind.from;
    }

    final proto = arrayProto;
    method(
      proto,
      'push',
      (thisValue, args) {
        final list = _mutable(thisValue);
        list.addAll(args);
        return list.length;
      },
      arity: 1,
      call1: (thisValue, first) {
        final list = _mutable(thisValue);
        list.add(first);
        return list.length;
      },
    );
    method(proto, 'pop', (thisValue, _) {
      final list = _mutable(thisValue);
      if (list.isEmpty) return undefined;
      return _unhole(list.removeLast());
    });
    method(proto, 'shift', (thisValue, _) {
      final list = _mutable(thisValue);
      if (list.isEmpty) return undefined;
      return _unhole(list.removeAt(0));
    });
    method(proto, 'unshift', (thisValue, args) {
      final list = _mutable(thisValue);
      list.insertAll(0, args);
      return list.length;
    }, arity: 1);
    method2(proto, 'slice', (thisValue, first, second) {
      final list = _list(thisValue);
      final start = relativeIndex(first, list.length, 0);
      final end = relativeIndex(second, list.length, list.length);
      if (start >= end) return newArray();
      return _derive(thisValue, list.sublist(start, end));
    }, arity: 2);
    method(proto, 'splice', (thisValue, args) {
      final list = _mutable(thisValue);
      final start = relativeIndex(argAt(args, 0), list.length, 0);
      final removeCount = switch (args.length) {
        0 => 0,
        1 => list.length - start,
        _ => toInteger(args[1]).clamp(0, list.length - start),
      };
      final removed = list.sublist(start, start + removeCount);
      list.replaceRange(start, start + removeCount, args.skip(2));
      return _derive(thisValue, removed);
    }, arity: 2);
    method(proto, 'concat', (thisValue, args) {
      final source = _list(thisValue);
      // Sized before it is built: an array joined to itself in a loop doubles
      // each turn, and the turn that goes too far must not get as far as
      // allocating.
      var projected = source.length;
      for (final argument in args) {
        projected += switch (argument) {
          final JsArray array => array.list.length,
          _ => 1,
        };
      }
      if (projected > JsArray.maxLength) {
        throwError('RangeError', 'Invalid array length');
      }
      if (projected >= Interpreter.shortArray) charge(projected);
      final result = List<Object?>.of(source);
      var holes = thisValue is JsArray && thisValue.hasHoles;
      for (final argument in args) {
        final spreadable = switch (argument) {
          final JsObject object => getProp(object, '@@isConcatSpreadable'),
          _ => undefined,
        };
        final spreads = switch (spreadable) {
          final Object? flag when identical(flag, undefined) =>
            argument is JsArray && argument is! JsArguments,
          final flag => toBoolean(flag),
        };
        if (!spreads) {
          result.add(argument);
          continue;
        }
        if (argument is JsArray) {
          result.addAll(argument.list);
          holes = holes || argument.hasHoles;
          continue;
        }
        result.addAll(listFrom(argument));
      }
      final array = JsArray(arrayProto, result);
      array.hasHoles = holes;
      return array;
    }, arity: 1);
    // Arrays being joined right now: one that holds itself joins as empty.
    final joining = <Object?>[];
    method1(proto, 'join', (thisValue, first) {
      final separator = switch (first) {
        final String text => text,
        final Object? value when identical(value, undefined) => ',',
        final value => toStringValue(value),
      };
      if (joining.any((open) => identical(open, thisValue))) return '';
      joining.add(thisValue);
      try {
        final items = _values(thisValue);
        final count = items.length;
        if (count == 0) return '';
        final buffer = StringBuffer();
        for (var index = 0; index < count; index++) {
          if (index > 0) buffer.write(separator);
          if (buffer.length > maxStringLength) {
            throwError('RangeError', 'Invalid string length');
          }
          switch (items[index]) {
            case final String text:
              buffer.write(text);
            case final int whole:
              buffer.write(whole);
            case final Object? item when isNullish(item):
              break;
            case final item:
              buffer.write(toStringValue(item));
          }
        }
        chargeString(buffer.length, buffer.length);
        return buffer.toString();
      } finally {
        joining.removeLast();
      }
    }, arity: 1);
    method(proto, 'toString', (thisValue, _) {
      final join = getProp(thisValue, 'join');
      if (join is JsFunction) return callFunction(join, thisValue, const []);
      return '[object ${className(thisValue)}]';
    });
    method(proto, 'reverse', (thisValue, _) {
      final list = _mutable(thisValue);
      final reversed = list.reversed.toList();
      list
        ..clear()
        ..addAll(reversed);
      return thisValue;
    });
    method2(proto, 'indexOf', (thisValue, first, second) {
      final list = _list(thisValue);
      final target = first;
      for (
        var index = relativeIndex(second, list.length, 0);
        index < list.length;
        index++
      ) {
        if (strictEquals(list[index], target)) return index;
      }
      return -1;
    }, arity: 1);
    method(proto, 'lastIndexOf', (thisValue, args) {
      final list = _list(thisValue);
      final target = argAt(args, 0);
      var from = list.length - 1;
      if (args.length > 1) {
        final position = toInteger(args[1]);
        from = switch (position < 0) {
          true => list.length + position,
          false => math.min(position, list.length - 1),
        };
      }
      for (var index = from; index >= 0; index--) {
        if (strictEquals(list[index], target)) return index;
      }
      return -1;
    }, arity: 1);
    method(proto, 'copyWithin', (thisValue, args) {
      final list = _mutable(thisValue);
      final target = relativeIndex(argAt(args, 0), list.length, 0);
      final start = relativeIndex(argAt(args, 1), list.length, 0);
      final end = relativeIndex(argAt(args, 2), list.length, list.length);
      final count = math.min(end - start, list.length - target);
      if (count > 0) {
        final copy = List<Object?>.of(list.sublist(start, start + count));
        for (var index = 0; index < count; index++) {
          list[target + index] = copy[index];
        }
      }
      return thisValue;
    }, arity: 2);
    method2(proto, 'includes', (thisValue, first, second) {
      final list = _values(thisValue);
      final target = first;
      for (
        var index = relativeIndex(second, list.length, 0);
        index < list.length;
        index++
      ) {
        if (sameValueZero(list[index], target)) return true;
      }
      return false;
    }, arity: 1);
    method1(proto, 'at', (thisValue, first) {
      final list = _values(thisValue);
      var index = toInteger(first);
      if (index < 0) index += list.length;
      if (index < 0 || index >= list.length) return undefined;
      return list[index];
    }, arity: 1);
    method(proto, 'toReversed', (thisValue, _) {
      return newArray(List<Object?>.of(_values(thisValue).reversed));
    });
    method(proto, 'toSorted', (thisValue, args) {
      final copy = newArray(List<Object?>.of(_values(thisValue)));
      return callFunction(getProp(proto, 'sort'), copy, args);
    }, arity: 1);
    method(proto, 'toSpliced', (thisValue, args) {
      final copy = newArray(List<Object?>.of(_values(thisValue)));
      callFunction(getProp(proto, 'splice'), copy, args);
      return copy;
    }, arity: 2);
    method2(proto, 'with', (thisValue, first, second) {
      final list = List<Object?>.of(_values(thisValue));
      var index = toInteger(first);
      if (index < 0) index += list.length;
      if (index < 0 || index >= list.length) {
        throwError('RangeError', 'Invalid index : $first');
      }
      list[index] = second;
      return newArray(list);
    }, arity: 2);
    method(proto, 'fill', (thisValue, args) {
      final list = _mutable(thisValue);
      final start = relativeIndex(argAt(args, 1), list.length, 0);
      final end = relativeIndex(argAt(args, 2), list.length, list.length);
      for (var index = start; index < end; index++) {
        list[index] = argAt(args, 0);
      }
      return thisValue;
    }, arity: 1);

    _iterating(proto);
    method1(proto, 'sort', (thisValue, first) {
      final list = _mutable(thisValue);
      final comparator = first;
      final sorted = List<Object?>.of(list);
      final holeCount = sorted.where((item) => identical(item, hole)).length;
      final withoutUndefined = sorted
          .where(
            (item) => !identical(item, undefined) && !identical(item, hole),
          )
          .toList();
      final undefinedCount =
          sorted.length - withoutUndefined.length - holeCount;
      _mergeSort(withoutUndefined, (a, b) {
        if (comparator is JsFunction) {
          final result = toNumber(call2(comparator, undefined, a, b));
          if (result.isNaN) return 0;
          return result.sign.toInt();
        }
        return toStringValue(a).compareTo(toStringValue(b));
      });
      list
        ..clear()
        ..addAll(withoutUndefined)
        ..addAll(List.filled(undefinedCount, undefined))
        ..addAll(List.filled(holeCount, hole));
      if (holeCount > 0 && thisValue is JsArray) thisValue.hasHoles = true;
      return thisValue;
    }, arity: 1);
    markLoop(proto, 'sort');
    method1(proto, 'flat', (thisValue, first) {
      final depth = switch (first) {
        final Object? value when identical(value, undefined) => 1,
        final value => toInteger(value),
      };
      return newArray(_flatten(_list(thisValue), depth));
    });
    method2(proto, 'flatMap', (thisValue, first, second) {
      final callback = _callable(first);
      final list = _list(thisValue);
      final result = <Object?>[];
      for (var index = 0; index < list.length; index++) {
        if (identical(list[index], hole)) continue;
        final mapped = call3(
          callback,
          second,
          list[index],
          index,
          thisValue,
        );
        if (mapped is JsArray) {
          result.addAll(mapped.list);
        } else {
          result.add(mapped);
        }
      }
      return newArray(result);
    }, arity: 1);
    // An array iterator reads the array as it is when each step runs, so
    // elements pushed while looping are visited.
    JsObject arrayIterator(
      Object? thisValue,
      Object? Function(int index, Object? element) project,
    ) {
      final list = _list(thisValue);
      var index = 0;
      return stepIterator(() {
        if (index >= list.length) return iterationDone;
        final position = index++;
        final element = list[position];
        return project(position, switch (identical(element, hole)) {
          true => undefined,
          false => element,
        });
      }, tag: 'Array Iterator');
    }

    method(
      proto,
      'keys',
      (thisValue, _) => arrayIterator(thisValue, (index, _) => index),
    );
    method(
      proto,
      'values',
      (thisValue, _) => arrayIterator(thisValue, (_, element) => element),
    );
    alias(proto, '@@iterator', 'values');
    method(
      proto,
      'entries',
      (thisValue, _) => arrayIterator(
        thisValue,
        (index, element) => newArray([index, element]),
      ),
    );
    accessor(constructor, '@@species', (thisValue, _) => thisValue);
    _installSpecies(proto);
  }

  /// Makes `map`, `filter` and the other methods that build a new array
  /// create it through `this.constructor[Symbol.species]`, so a subclass of
  /// Array gets its own kind back.
  void _installSpecies(JsObject proto) =>
      afterFill(proto, () => _speciesMethods(proto));

  void _speciesMethods(JsObject proto) {
    for (final name in const [
      'map',
      'filter',
      'slice',
      'splice',
      'concat',
      'flat',
      'flatMap',
    ]) {
      final original = proto.lookup(name);
      if (original is! NativeFunction) continue;
      Object? species(Object? thisValue, Object? result) {
        if (thisValue is! JsArray || result is! JsArray) return result;
        if (identical(thisValue.proto, arrayProto)) return result;
        return _speciesCopy(thisValue, result);
      }

      final one = original.call1;
      final two = original.call2;
      // The forms without an argument list and the loop the interpreter
      // runs callbacks in stay, so wrapping costs a plain array nothing.
      proto.put(
        name,
        NativeFunction(
          functionProto,
          name,
          (thisValue, args) =>
              species(thisValue, original.call(thisValue, args)),
          arity: original.arity,
          call1: switch (one) {
            final call? => (thisValue, a) => species(
              thisValue,
              call(thisValue, a),
            ),
            null => null,
          },
          call2: switch (two) {
            final call? => (thisValue, a, b) => species(
              thisValue,
              call(thisValue, a, b),
            ),
            null => null,
          },
        )..loopKind = original.loopKind,
      );
    }
  }

  /// `Array.from` and `Array.of` build their result with the constructor they
  /// are called on, so `MyArray.from(...)` is a `MyArray`.
  Object? _viaReceiver(Object? receiver, JsArray result) {
    if (receiver is! JsFunction) return result;
    if (identical(receiver, globalObject.lookup('Array'))) return result;
    if (!receiver.isConstructor) return result;
    final created = construct(receiver, const []);
    if (created is! JsArray) return result;
    created.list.addAll(result.list);
    return created;
  }

  /// [result] rebuilt as an instance of the species constructor of
  /// [original], or [result] itself when that is plain Array.
  Object? _speciesCopy(JsArray original, JsArray result) {
    var species = getProp(original, 'constructor');
    if (species is JsObject) species = getProp(species, '@@species');
    if (species is! JsFunction) return result;
    final arrayConstructor = globalObject.lookup('Array');
    if (identical(species, arrayConstructor)) return result;
    final created = construct(species, [0]);
    if (created is JsArray) {
      created.list
        ..clear()
        ..addAll(result.list);
      created.hasHoles = result.hasHoles;
      return created;
    }
    if (created is! JsObject) return result;
    for (var index = 0; index < result.list.length; index++) {
      setElem(created, index, result.list[index]);
    }
    setProp(created, 'length', result.list.length);
    return created;
  }

  String className(Object? value) => switch (value) {
    final JsObject object => object.className,
    _ => 'Object',
  };

  JsArray _makeArray(List<Object?> args, JsObject proto) {
    if (args.length == 1 && args.first is num) {
      final length = args.first as num;
      final isInvalid = length < 0 || length != length.truncate();
      if (isInvalid || length > JsArray.maxLength) {
        throwError('RangeError', 'Invalid array length');
      }
      charge(length.toInt());
      return JsArray(
        proto,
        List<Object?>.filled(length.toInt(), hole, growable: true),
      )..hasHoles = length > 0;
    }
    return JsArray(proto, List<Object?>.of(args));
  }

  Object? _unhole(Object? item) {
    if (identical(item, hole)) return undefined;
    return item;
  }

  /// A new array holding [items], holey when [source] is.
  JsArray _derive(Object? source, List<Object?> items) {
    final array = newArray(items);
    if (source is JsArray && source.hasHoles) array.hasHoles = true;
    return array;
  }

  /// The elements of the array [thisValue] with holes read as `undefined`.
  List<Object?> _values(Object? thisValue) {
    if (thisValue is JsArray) return thisValue.values;
    return _list(thisValue);
  }

  /// The list an in-place method works on. A plain array-like (a jQuery
  /// object, an `arguments`-shaped record) is written through its own
  /// properties, so `push.call(arrayLike, x)` changes the receiver.
  List<Object?> _mutable(Object? thisValue) {
    if (thisValue is JsArray) return thisValue.list;
    if (thisValue is JsObject) return _ObjectList(this, thisValue);
    return _list(thisValue);
  }

  List<Object?> _list(Object? thisValue) {
    if (thisValue is JsArray) return thisValue.list;
    if (thisValue is String) return thisValue.split('');
    // A proxy is read and written through its own operations, so traps see
    // what `push` and friends do.
    if (thisValue is JsProxy) return _ObjectList(this, thisValue);
    if (thisValue is JsObject) return List<Object?>.of(listFrom(thisValue));
    throwError('TypeError', 'Array method called on incompatible receiver');
  }

  /// Lets the interpreter run the callbacks of the built-in [name] in its own
  /// loop when the receiver is an array and the callback is script code.
  void markLoop(JsObject proto, String name) {
    final kind = switch (name) {
      'forEach' => LoopKind.forEach,
      'map' => LoopKind.map,
      'filter' => LoopKind.filter,
      'find' => LoopKind.find,
      'findIndex' => LoopKind.findIndex,
      'some' => LoopKind.some,
      'every' => LoopKind.every,
      'reduce' => LoopKind.reduce,
      'sort' => LoopKind.sort,
      _ => LoopKind.none,
    };
    if (kind == LoopKind.none) return;
    afterFill(proto, () {
      if (proto.lookup(name) case final NativeFunction native) {
        native.loopKind = kind;
      }
    });
  }

  JsFunction _callable(Object? value) {
    if (value is JsFunction) return value;
    throwError('TypeError', '${describe(value)} is not a function');
  }

  List<Object?> _spreadInto(Object? source, List<Object?> sink) {
    if (source is JsArray) return List<Object?>.of(source.values);
    if (source is String) return source.runes.map(String.fromCharCode).toList();
    if (source is JsMap) {
      return [
        for (final entry in source.entries.entries)
          newArray([entry.key, entry.value]),
      ];
    }
    if (source is JsSet) return source.items.toList();
    if (source is JsObject) {
      final factory = source.lookup('@@iterator');
      if (factory is JsFunction) {
        final iterator = callFunction(factory, source, const []);
        final result = <Object?>[];
        while (true) {
          final step = callFunction(
            getProp(iterator, 'next'),
            iterator,
            const [],
          );
          if (toBoolean(getProp(step, 'done'))) return result;
          result.add(getProp(step, 'value'));
        }
      }
    }
    return sink;
  }

  void _iterating(JsObject proto) {
    void iterate(
      String name,
      Object? Function(
        List<Object?> list,
        JsFunction callback,
        Object? thisArg,
        Object? self,
      )
      body,
    ) {
      method(proto, name, (thisValue, args) {
        return body(
          _list(thisValue),
          _callable(argAt(args, 0)),
          argAt(args, 1),
          thisValue,
        );
      }, arity: 1);
      markLoop(proto, name);
    }

    iterate('forEach', (list, callback, thisArg, self) {
      for (var index = 0; index < list.length; index++) {
        final item = list[index];
        if (identical(item, hole)) continue;
        call3(callback, thisArg, item, index, self);
      }
      return undefined;
    });
    iterate('map', (list, callback, thisArg, self) {
      final result = <Object?>[];
      var holes = false;
      for (var index = 0; index < list.length; index++) {
        final item = list[index];
        if (identical(item, hole)) {
          result.add(hole);
          holes = true;
          continue;
        }
        result.add(call3(callback, thisArg, item, index, self));
      }
      final array = newArray(result);
      array.hasHoles = holes;
      return array;
    });
    iterate('filter', (list, callback, thisArg, self) {
      final result = <Object?>[];
      for (var index = 0; index < list.length; index++) {
        final item = list[index];
        if (identical(item, hole)) continue;
        if (toBoolean(call3(callback, thisArg, item, index, self))) {
          result.add(item);
        }
      }
      return newArray(result);
    });
    iterate('find', (list, callback, thisArg, self) {
      for (var index = 0; index < list.length; index++) {
        final item = _unhole(list[index]);
        if (toBoolean(call3(callback, thisArg, item, index, self))) {
          return item;
        }
      }
      return undefined;
    });
    iterate('findIndex', (list, callback, thisArg, self) {
      for (var index = 0; index < list.length; index++) {
        if (toBoolean(
          call3(callback, thisArg, _unhole(list[index]), index, self),
        )) {
          return index;
        }
      }
      return -1;
    });
    iterate('findLast', (list, callback, thisArg, self) {
      for (var index = list.length - 1; index >= 0; index--) {
        final item = _unhole(list[index]);
        if (toBoolean(call3(callback, thisArg, item, index, self))) {
          return item;
        }
      }
      return undefined;
    });
    iterate('findLastIndex', (list, callback, thisArg, self) {
      for (var index = list.length - 1; index >= 0; index--) {
        if (toBoolean(
          call3(callback, thisArg, _unhole(list[index]), index, self),
        )) {
          return index;
        }
      }
      return -1;
    });
    iterate('some', (list, callback, thisArg, self) {
      for (var index = 0; index < list.length; index++) {
        if (identical(list[index], hole)) continue;
        if (toBoolean(
          call3(callback, thisArg, list[index], index, self),
        )) {
          return true;
        }
      }
      return false;
    });
    iterate('every', (list, callback, thisArg, self) {
      for (var index = 0; index < list.length; index++) {
        if (identical(list[index], hole)) continue;
        if (!toBoolean(
          call3(callback, thisArg, list[index], index, self),
        )) {
          return false;
        }
      }
      return true;
    });
    method(proto, 'reduce', (thisValue, args) {
      final list = _list(thisValue);
      final callback = _callable(argAt(args, 0));
      var index = 0;
      Object? accumulator;
      if (args.length > 1) {
        accumulator = args[1];
      } else {
        while (index < list.length && identical(list[index], hole)) {
          index++;
        }
        if (index >= list.length) {
          throwError(
            'TypeError',
            'Reduce of empty array with no initial value',
          );
        }
        accumulator = list[index++];
      }
      for (; index < list.length; index++) {
        if (identical(list[index], hole)) continue;
        accumulator = call4(
          callback,
          undefined,
          accumulator,
          list[index],
          index,
          thisValue,
        );
      }
      return accumulator;
    }, arity: 1);
    markLoop(proto, 'reduce');
    method(proto, 'reduceRight', (thisValue, args) {
      final list = _list(thisValue);
      final callback = _callable(argAt(args, 0));
      var index = list.length - 1;
      Object? accumulator;
      if (args.length > 1) {
        accumulator = args[1];
      } else {
        while (index >= 0 && identical(list[index], hole)) {
          index--;
        }
        if (index < 0) {
          throwError(
            'TypeError',
            'Reduce of empty array with no initial value',
          );
        }
        accumulator = list[index--];
      }
      for (; index >= 0; index--) {
        if (identical(list[index], hole)) continue;
        accumulator = call4(
          callback,
          undefined,
          accumulator,
          list[index],
          index,
          thisValue,
        );
      }
      return accumulator;
    }, arity: 1);
  }

  List<Object?> _flatten(List<Object?> list, int depth) {
    final result = <Object?>[];
    for (final item in list) {
      if (identical(item, hole)) continue;
      if (item is JsArray && depth > 0) {
        result.addAll(_flatten(item.list, depth - 1));
      } else {
        result.add(item);
      }
    }
    return result;
  }

  /// A stable sort, as `Array.prototype.sort` requires.
  void _mergeSort(List<Object?> items, int Function(Object?, Object?) compare) {
    if (items.length < 2) return;
    final middle = items.length ~/ 2;
    final left = items.sublist(0, middle);
    final right = items.sublist(middle);
    _mergeSort(left, compare);
    _mergeSort(right, compare);
    var i = 0;
    var j = 0;
    var k = 0;
    while (i < left.length && j < right.length) {
      if (compare(left[i], right[j]) <= 0) {
        items[k++] = left[i++];
      } else {
        items[k++] = right[j++];
      }
    }
    while (i < left.length) {
      items[k++] = left[i++];
    }
    while (j < right.length) {
      items[k++] = right[j++];
    }
  }
}

/// An object seen as a list: element reads and writes go through the
/// interpreter, so a proxy's traps run.
final class _ObjectList extends ListBase<Object?> {
  _ObjectList(this._interpreter, this._object);

  final Interpreter _interpreter;
  final JsObject _object;

  @override
  int get length =>
      _interpreter.toInteger(_interpreter.getProp(_object, 'length'));

  @override
  set length(int value) => _interpreter.setProp(_object, 'length', value);

  @override
  Object? operator [](int index) => _interpreter.getElem(_object, index);

  @override
  void operator []=(int index, Object? value) =>
      _interpreter.setElem(_object, index, value);
}
