import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/modern.dart';
import 'package:fluffy_js/src/vm/collection_keys.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/live_cursor.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension CollectionBuiltins on Interpreter {
  void installCollections() {
    _installMap('Map');
    _installMap('WeakMap');
    _installSet('Set');
    _installSet('WeakSet');
  }

  void _installMap(String name) {
    final proto = JsObject(objectProto)..hidesFromEnumeration = true;
    final constructor = defineConstructor(
      name,
      proto,
      (_, _) => throwError('TypeError', "Constructor $name requires 'new'"),
      (args, target) {
        final map = JsMap(prototypeFor(target, proto));
        final initial = argAt(args, 0);
        if (!isNullish(initial)) {
          for (final entry in listFromIterable(initial)) {
            map.entries[keyCollection(getElem(entry, 0))] = getElem(entry, 1);
          }
        }
        return map;
      },
    );
    JsMap self(Object? value) {
      if (value is JsMap) return value;
      throwError('TypeError', 'Method called on incompatible receiver');
    }

    if (name == 'Map') {
      method2(constructor, 'groupBy', (_, first, second) {
        final callback = second;
        if (callback is! JsFunction) {
          throwError('TypeError', '${describe(callback)} is not a function');
        }
        final result = JsMap(proto);
        var index = 0;
        for (final item in listFromIterable(first)) {
          final key = keyCollection(
            call2(callback, undefined, item, index++),
          );
          switch (result.entries[key]) {
            case final JsArray bucket:
              bucket.list.add(item);
            default:
              result.entries[key] = newArray([item]);
          }
        }
        return result;
      }, arity: 2);
    }
    final weak = name.startsWith('Weak');
    void requireWeakKey(Object? key) {
      if (!weak) return;
      if (key is JsObject || key is JsSymbol) return;
      throwError('TypeError', 'Invalid value used as weak map key');
    }

    method1(
      proto,
      'get',
      (thisValue, first) =>
          self(thisValue).entries[keyCollection(first)] ??
          _missingToUndefined(self(thisValue), first),
      arity: 1,
    );
    method2(proto, 'set', (thisValue, first, second) {
      requireWeakKey(first);
      final map = self(thisValue);
      map.entries[keyCollection(first)] = second;
      map.additions++;
      return thisValue;
    }, arity: 2);
    method1(
      proto,
      'has',
      (thisValue, first) =>
          self(thisValue).entries.containsKey(keyCollection(first)),
      arity: 1,
    );
    method1(proto, 'delete', (thisValue, first) {
      final map = self(thisValue);
      final key = keyCollection(first);
      final had = map.entries.containsKey(key);
      map.entries.remove(key);
      return had;
    }, arity: 1);
    method(proto, 'clear', (thisValue, _) {
      self(thisValue).entries.clear();
      return undefined;
    });
    accessor(proto, 'size', (thisValue, _) => self(thisValue).entries.length);
    method2(proto, 'forEach', (thisValue, first, second) {
      final callback = first;
      for (final entry in List.of(self(thisValue).entries.entries)) {
        call3(
          callback,
          second,
          entry.value,
          unkeyCollection(entry.key),
          thisValue,
        );
      }
      return undefined;
    }, arity: 1);
    JsObject mapIterator(
      JsMap map,
      Object? Function(Object?) project,
    ) {
      final cursor = LiveCursor(
        () => map.entries.keys.toList(),
        map.entries.containsKey,
        () => map.additions,
      );
      return stepIterator(() {
        final key = cursor.next();
        if (identical(key, iterationDone)) return key;
        return project(key);
      }, tag: 'Map Iterator');
    }

    method(
      proto,
      'keys',
      (thisValue, _) => mapIterator(self(thisValue), unkeyCollection),
    );
    method(proto, 'values', (thisValue, _) {
      final map = self(thisValue);
      return mapIterator(map, (key) => map.entries[key]);
    });
    method(proto, 'entries', (thisValue, _) {
      final map = self(thisValue);
      return mapIterator(
        map,
        (key) => newArray([unkeyCollection(key), map.entries[key]]),
      );
    });
    proto.put('@@iterator', proto.lookup('entries'));
  }

  Object? _missingToUndefined(JsMap map, Object? key) {
    final normalized = keyCollection(key);
    if (map.entries.containsKey(normalized)) return map.entries[normalized];
    return undefined;
  }

  void _installSet(String name) {
    final proto = JsObject(objectProto)..hidesFromEnumeration = true;
    defineConstructor(
      name,
      proto,
      (_, _) => throwError('TypeError', "Constructor $name requires 'new'"),
      (args, target) {
        final set = JsSet(prototypeFor(target, proto));
        final initial = argAt(args, 0);
        if (!isNullish(initial)) {
          for (final item in listFromIterable(initial)) {
            set.items.add(keyCollection(item));
          }
        }
        return set;
      },
    );
    JsSet self(Object? value) {
      if (value is JsSet) return value;
      throwError('TypeError', 'Method called on incompatible receiver');
    }

    final weakSet = name.startsWith('Weak');
    method1(proto, 'add', (thisValue, first) {
      final key = first;
      if (weakSet && key is! JsObject && key is! JsSymbol) {
        throwError('TypeError', 'Invalid value used in weak set');
      }
      final set = self(thisValue);
      set.items.add(keyCollection(first));
      set.additions++;
      return thisValue;
    }, arity: 1);
    method1(
      proto,
      'has',
      (thisValue, first) =>
          self(thisValue).items.contains(keyCollection(first)),
      arity: 1,
    );
    method1(
      proto,
      'delete',
      (thisValue, first) => self(thisValue).items.remove(keyCollection(first)),
      arity: 1,
    );
    method(proto, 'clear', (thisValue, _) {
      self(thisValue).items.clear();
      return undefined;
    });
    accessor(proto, 'size', (thisValue, _) => self(thisValue).items.length);
    method2(proto, 'forEach', (thisValue, first, second) {
      final callback = first;
      for (final item in self(thisValue).items.toList()) {
        call3(
          callback,
          second,
          unkeyCollection(item),
          unkeyCollection(item),
          thisValue,
        );
      }
      return undefined;
    }, arity: 1);
    JsObject setIterator(JsSet set, Object? Function(Object?) project) {
      final cursor = LiveCursor(
        () => set.items.toList(),
        set.items.contains,
        () => set.additions,
      );
      return stepIterator(() {
        final key = cursor.next();
        if (identical(key, iterationDone)) return key;
        return project(key);
      }, tag: 'Set Iterator');
    }

    method(
      proto,
      'values',
      (thisValue, _) => setIterator(self(thisValue), unkeyCollection),
    );
    proto.put('@@iterator', proto.lookup('values'));
    proto.put('keys', proto.lookup('values'));
    method(
      proto,
      'entries',
      (thisValue, _) => setIterator(
        self(thisValue),
        (key) => newArray([unkeyCollection(key), unkeyCollection(key)]),
      ),
    );
  }

  /// Values of an iterable or array-like for constructors.
  List<Object?> listFromIterable(Object? source) {
    if (source is JsArray) return source.values;
    if (source is String) return source.split('');
    if (source is JsSet) {
      return [for (final item in source.items) unkeyCollection(item)];
    }
    if (source is JsMap) {
      return [
        for (final entry in source.entries.entries)
          newArray([unkeyCollection(entry.key), entry.value]),
      ];
    }
    return listFrom(source);
  }

  // ───────────── Promise ─────────────

  void installPromise() {
    final constructor = defineConstructor(
      'Promise',
      promiseProto,
      (_, _) => throwError(
        'TypeError',
        "Promise constructor cannot be invoked without 'new'",
      ),
      (args, target) {
        final executor = argAt(args, 0);
        if (executor is! JsFunction) {
          throwError('TypeError', 'Promise resolver is not a function');
        }
        final promise = JsPromise(prototypeFor(target, promiseProto));
        final resolve = makeNative('resolve', (_, values) {
          resolvePromise(promise, argAt(values, 0));
          return undefined;
        }, arity: 1);
        final reject = makeNative('reject', (_, values) {
          rejectPromise(promise, argAt(values, 0));
          return undefined;
        }, arity: 1);
        try {
          call2(executor, undefined, resolve, reject);
        } on JsThrow catch (thrown) {
          rejectPromise(promise, thrown.value);
        }
        return promise;
      },
      arity: 1,
    );
    method(constructor, 'withResolvers', (_, _) {
      final promise = newPromise();
      final result = newObject()..put('promise', promise);
      result.put(
        'resolve',
        makeNative('resolve', (_, values) {
          resolvePromise(promise, argAt(values, 0));
          return undefined;
        }, arity: 1),
      );
      result.put(
        'reject',
        makeNative('reject', (_, values) {
          rejectPromise(promise, argAt(values, 0));
          return undefined;
        }, arity: 1),
      );
      return result;
    });
    method1(
      constructor,
      'resolve',
      (_, first) => promiseResolveValue(first),
      arity: 1,
    );
    method1(constructor, 'reject', (_, first) {
      final promise = newPromise();
      rejectPromise(promise, first);
      return promise;
    }, arity: 1);
    method1(
      constructor,
      'all',
      (_, first) => _combine(listFromIterable(first), _Mode.all),
      arity: 1,
    );
    method1(
      constructor,
      'allSettled',
      (_, first) => _combine(listFromIterable(first), _Mode.allSettled),
      arity: 1,
    );
    method1(
      constructor,
      'any',
      (_, first) => _combine(listFromIterable(first), _Mode.any),
      arity: 1,
    );
    method1(constructor, 'race', (_, first) {
      final result = newPromise();
      for (final item in listFromIterable(first)) {
        final promise = promiseResolveValue(item);
        promiseThen(
          promise,
          makeNative('', (_, values) {
            resolvePromise(result, argAt(values, 0));
            return undefined;
          }),
          makeNative('', (_, values) {
            rejectPromise(result, argAt(values, 0));
            return undefined;
          }),
        );
      }
      return result;
    }, arity: 1);
    method2(promiseProto, 'then', (thisValue, first, second) {
      if (thisValue is! JsPromise) {
        throwError(
          'TypeError',
          'Promise.prototype.then called on incompatible receiver',
        );
      }
      return promiseThen(thisValue, first, second);
    }, arity: 2);
    method1(promiseProto, 'catch', (thisValue, first) {
      if (thisValue is! JsPromise) {
        throwError(
          'TypeError',
          'Promise.prototype.catch called on incompatible receiver',
        );
      }
      return promiseThen(thisValue, undefined, first);
    }, arity: 1);
    method1(promiseProto, 'finally', (thisValue, first) {
      if (thisValue is! JsPromise) {
        throwError(
          'TypeError',
          'Promise.prototype.finally called on incompatible receiver',
        );
      }
      final callback = first;
      if (callback is! JsFunction) {
        return promiseThen(thisValue, callback, callback);
      }
      return promiseThen(
        thisValue,
        makeNative('', (_, values) {
          final result = callFunction(callback, undefined, const []);
          final wait = promiseResolveValue(result);
          return promiseThen(
            wait,
            makeNative('', (_, _) => argAt(values, 0)),
            undefined,
          );
        }),
        makeNative('', (_, values) {
          final result = callFunction(callback, undefined, const []);
          final wait = promiseResolveValue(result);
          return promiseThen(
            wait,
            makeNative('', (_, _) => throw JsThrow(argAt(values, 0))),
            undefined,
          );
        }),
      );
    }, arity: 1);
  }

  JsPromise _combine(List<Object?> items, _Mode mode) {
    final result = newPromise();
    if (items.isEmpty) {
      switch (mode) {
        case _Mode.any:
          rejectPromise(
            result,
            aggregateError(const [], 'All promises were rejected'),
          );
        default:
          resolvePromise(result, newArray());
      }
      return result;
    }
    final values = List<Object?>.filled(items.length, undefined);
    var remaining = items.length;
    for (var index = 0; index < items.length; index++) {
      final position = index;
      final promise = promiseResolveValue(items[index]);
      promiseThen(
        promise,
        makeNative('', (_, args) {
          final value = argAt(args, 0);
          switch (mode) {
            case _Mode.all:
              values[position] = value;
            case _Mode.allSettled:
              final record = newObject();
              record.put('status', 'fulfilled');
              record.put('value', value);
              values[position] = record;
            case _Mode.any:
              resolvePromise(result, value);
              return undefined;
          }
          remaining--;
          if (remaining == 0) resolvePromise(result, newArray(values));
          return undefined;
        }),
        makeNative('', (_, args) {
          final reason = argAt(args, 0);
          switch (mode) {
            case _Mode.all:
              rejectPromise(result, reason);
              return undefined;
            case _Mode.allSettled:
              final record = newObject();
              record.put('status', 'rejected');
              record.put('reason', reason);
              values[position] = record;
            case _Mode.any:
              values[position] = reason;
          }
          remaining--;
          if (remaining == 0) {
            switch (mode) {
              case _Mode.any:
                rejectPromise(
                  result,
                  aggregateError(values, 'All promises were rejected'),
                );
              default:
                resolvePromise(result, newArray(values));
            }
          }
          return undefined;
        }),
      );
    }
    return result;
  }
}

enum _Mode { all, allSettled, any }
