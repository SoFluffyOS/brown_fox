import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/inspect.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `WeakRef`: holds its target without keeping it alive.
final class JsWeakRef extends JsObject {
  JsWeakRef(super.proto, Object target) : reference = WeakReference(target);

  final WeakReference<Object> reference;

  @override
  String get className => 'WeakRef';
}

/// Newer built-ins: `AggregateError`, `WeakRef`, `FinalizationRegistry`,
/// iterator helpers, the ES2025 `Set` methods and a few static helpers.
extension ModernBuiltins on Interpreter {
  void installModern() {
    _installAggregateError();
    _installWeakRef();
    _installIteratorHelpers();
    _installSetMethods();
    _installStatics();
    _installEval();
  }

  /// `eval`. A direct call carries the caller's scope as a hidden last
  /// argument and sees its variables; any other call runs in the global scope.
  void _installEval() {
    method(globalObject, 'eval', (_, args) {
      final last = args.lastOrNull;
      final isDirect = last is JsArray && last.list.firstOrNull is List<String>;
      final source = switch (isDirect && args.length == 1) {
        true => undefined,
        false => argAt(args, 0),
      };
      if (source is! String) return source;
      ensureStringCompiles();
      try {
        if (last is JsArray && isDirect) {
          return evalWithScope(source, last.list);
        }
        return evalSource(source);
      } on JsSyntaxError catch (error) {
        throwError('SyntaxError', error.message);
      }
    }, arity: 1);
    globalObject.nonEnumerable = {...?globalObject.nonEnumerable, 'eval'};
  }

  /// An `AggregateError` carrying [errors].
  JsErrorObject aggregateError(List<Object?> errors, String message) {
    final error = makeError('AggregateError', message);
    error
      ..put('errors', newArray(errors))
      ..nonEnumerable = {...?error.nonEnumerable, 'errors'};
    return error;
  }

  void _installAggregateError() {
    final proto = JsObject(errorProto)..hidesFromEnumeration = true;
    proto
      ..put('name', 'AggregateError')
      ..put('message', '');
    errorProtos['AggregateError'] = proto;
    JsErrorObject build(List<Object?> args, JsObject target) {
      final errors = listFromIterable(argAt(args, 0));
      final message = switch (argAt(args, 1)) {
        final value when identical(value, undefined) => '',
        final value => toStringValue(value),
      };
      final error = JsErrorObject(prototypeFor(target, proto))
        ..put('message', message);
      error.put('stack', 'AggregateError: $message${stackTrace()}');
      error.put('errors', newArray(errors));
      final options = argAt(args, 2);
      if (options is JsObject && options.hasOwn('cause')) {
        error.put('cause', getProp(options, 'cause'));
      }
      error.nonEnumerable = {'message', 'stack', 'errors', 'cause'};
      return error;
    }

    late final NativeFunction constructor;
    constructor = defineConstructor(
      'AggregateError',
      proto,
      (_, args) => build(args, constructor.lookup('prototype') as JsObject),
      build,
      arity: 2,
    );
    final base = globalObject.lookup('Error');
    if (base is JsObject) constructor.proto = base;
  }

  void _installWeakRef() {
    final refProto = JsObject(objectProto)..hidesFromEnumeration = true;
    defineConstructor(
      'WeakRef',
      refProto,
      (_, _) => throwError('TypeError', "Constructor WeakRef requires 'new'"),
      (args, target) {
        final value = argAt(args, 0);
        if (value is! JsObject) {
          throwError('TypeError', 'WeakRef: target must be an object');
        }
        return JsWeakRef(prototypeFor(target, refProto), value);
      },
      arity: 1,
    );
    method(refProto, 'deref', (thisValue, _) {
      if (thisValue is! JsWeakRef) {
        throwError(
          'TypeError',
          'Method WeakRef.prototype.deref called on incompatible receiver',
        );
      }
      return thisValue.reference.target ?? undefined;
    });
    refProto.put('@@toStringTag', 'WeakRef');

    final registryProto = JsObject(objectProto)..hidesFromEnumeration = true;
    defineConstructor(
      'FinalizationRegistry',
      registryProto,
      (_, _) => throwError(
        'TypeError',
        "Constructor FinalizationRegistry requires 'new'",
      ),
      (args, target) {
        if (argAt(args, 0) is! JsFunction) {
          throwError(
            'TypeError',
            'FinalizationRegistry: cleanup must be callable',
          );
        }
        return JsObject(prototypeFor(target, registryProto));
      },
      arity: 1,
    );
    // Cleanup callbacks are only a courtesy, so none ever run.
    method(registryProto, 'register', (_, _) => undefined, arity: 2);
    method(registryProto, 'unregister', (_, _) => false, arity: 1);
    registryProto.put('@@toStringTag', 'FinalizationRegistry');
  }

  // ───────────── iterator helpers ─────────────

  /// Reads the `next` function of [iterator] once, for helpers to reuse.
  Object? Function() _stepper(Object? iterator) {
    final next = getProp(iterator, 'next');
    return () => callFunction(next, iterator, const []);
  }

  void _installIteratorHelpers() {
    final proto = JsObject(objectProto)..hidesFromEnumeration = true;
    iteratorProto = proto;
    generatorProto.proto = proto;
    asyncGeneratorProto.proto = objectProto;
    method(proto, '@@iterator', (thisValue, _) => thisValue);
    final constructor = defineConstructor(
      'Iterator',
      proto,
      (_, _) => throwError('TypeError', "Constructor Iterator requires 'new'"),
      (_, target) {
        if (target == globalObject.lookup('Iterator')) {
          throwError(
            'TypeError',
            'Abstract class Iterator not directly constructable',
          );
        }
        return JsObject(prototypeFor(target, proto));
      },
    );
    proto.put('@@toStringTag', 'Iterator');
    fillOnFirstUse([proto, constructor], () {
      JsObject helper(
        Object? source,
        Object? Function(Object? Function() next, void Function() close) make,
      ) {
        final next = _stepper(source);
        final result = JsObject(proto);
        var finished = false;
        void close() {
          if (finished) return;
          finished = true;
          final back = getProp(source, 'return');
          if (back is JsFunction) callFunction(back, source, const []);
        }

        final step = make(next, close);
        method(result, 'next', (_, _) {
          if (finished) {
            return newObject()
              ..put('value', undefined)
              ..put('done', true);
          }
          final produced = callFunction(step, undefined, const []);
          if (produced is JsObject && produced.lookup('done') == true) {
            finished = true;
          }
          return produced;
        });
        method(result, 'return', (_, _) {
          close();
          return newObject()
            ..put('value', undefined)
            ..put('done', true);
        });
        result.nonEnumerable = {'next', 'return'};
        return result;
      }

      JsObject stepResult(Object? value, {required bool done}) => newObject()
        ..put('value', value)
        ..put('done', done);

      JsFunction callback(List<Object?> args, String name) {
        final function = argAt(args, 0);
        if (function is! JsFunction) {
          throwError(
            'TypeError',
            '${inspect(function, top: false)} is not a function',
          );
        }
        return function;
      }

      method(proto, 'map', (thisValue, args) {
        final mapper = callback(args, 'map');
        var counter = 0;
        return helper(thisValue, (next, close) {
          return makeNative('', (_, _) {
            final step = next();
            if (toBoolean(getProp(step, 'done'))) {
              return stepResult(undefined, done: true);
            }
            try {
              return stepResult(
                call2(mapper, undefined, getProp(step, 'value'), counter++),
                done: false,
              );
            } on JsThrow {
              close();
              rethrow;
            }
          });
        });
      }, arity: 1);
      method(proto, 'filter', (thisValue, args) {
        final predicate = callback(args, 'filter');
        var counter = 0;
        return helper(thisValue, (next, close) {
          return makeNative('', (_, _) {
            while (true) {
              final step = next();
              if (toBoolean(getProp(step, 'done'))) {
                return stepResult(undefined, done: true);
              }
              final value = getProp(step, 'value');
              try {
                if (toBoolean(
                  call2(predicate, undefined, value, counter++),
                )) {
                  return stepResult(value, done: false);
                }
              } on JsThrow {
                close();
                rethrow;
              }
            }
          });
        });
      }, arity: 1);
      method1(proto, 'take', (thisValue, first) {
        final limit = toNumber(first);
        if (limit.isNaN || limit < 0) {
          throwError(
            'RangeError',
            '${inspect(first, top: false)} must be positive',
          );
        }
        var remaining = limit;
        return helper(thisValue, (next, close) {
          return makeNative('', (_, _) {
            if (remaining <= 0) {
              close();
              return stepResult(undefined, done: true);
            }
            remaining--;
            final step = next();
            if (toBoolean(getProp(step, 'done'))) {
              return stepResult(undefined, done: true);
            }
            return stepResult(getProp(step, 'value'), done: false);
          });
        });
      }, arity: 1);
      method1(proto, 'drop', (thisValue, first) {
        final limit = toNumber(first);
        if (limit.isNaN || limit < 0) {
          throwError(
            'RangeError',
            '${inspect(first, top: false)} must be positive',
          );
        }
        var toSkip = limit;
        return helper(thisValue, (next, close) {
          return makeNative('', (_, _) {
            while (toSkip > 0) {
              toSkip--;
              final skipped = next();
              if (toBoolean(getProp(skipped, 'done'))) {
                return stepResult(undefined, done: true);
              }
            }
            final step = next();
            if (toBoolean(getProp(step, 'done'))) {
              return stepResult(undefined, done: true);
            }
            return stepResult(getProp(step, 'value'), done: false);
          });
        });
      }, arity: 1);
      method(proto, 'flatMap', (thisValue, args) {
        final mapper = callback(args, 'flatMap');
        var counter = 0;
        Object? Function()? inner;
        return helper(thisValue, (next, close) {
          return makeNative('', (_, _) {
            while (true) {
              final current = inner;
              if (current != null) {
                final step = current();
                if (!toBoolean(getProp(step, 'done'))) {
                  return stepResult(getProp(step, 'value'), done: false);
                }
                inner = null;
              }
              final outer = next();
              if (toBoolean(getProp(outer, 'done'))) {
                return stepResult(undefined, done: true);
              }
              final mapped = call2(
                mapper,
                undefined,
                getProp(outer, 'value'),
                counter++,
              );
              final method = getProp(mapped, '@@iterator');
              if (method is! JsFunction) {
                close();
                throwError(
                  'TypeError',
                  'flatMap callback must return an iterable',
                );
              }
              inner = _stepper(callFunction(method, mapped, const []));
            }
          });
        });
      }, arity: 1);

      Object? consume(
        Object? thisValue,
        bool Function(Object? value, int index) visit,
      ) {
        final next = _stepper(thisValue);
        var index = 0;
        while (true) {
          final step = next();
          if (toBoolean(getProp(step, 'done'))) return null;
          if (!visit(getProp(step, 'value'), index++)) {
            final back = getProp(thisValue, 'return');
            if (back is JsFunction) callFunction(back, thisValue, const []);
            return null;
          }
        }
      }

      method(proto, 'toArray', (thisValue, _) {
        final items = <Object?>[];
        consume(thisValue, (value, _) {
          items.add(value);
          return true;
        });
        return newArray(items);
      });
      method(proto, 'forEach', (thisValue, args) {
        final function = callback(args, 'forEach');
        consume(thisValue, (value, index) {
          call2(function, undefined, value, index);
          return true;
        });
        return undefined;
      }, arity: 1);
      method(proto, 'some', (thisValue, args) {
        final function = callback(args, 'some');
        var found = false;
        consume(thisValue, (value, index) {
          if (toBoolean(call2(function, undefined, value, index))) {
            found = true;
            return false;
          }
          return true;
        });
        return found;
      }, arity: 1);
      method(proto, 'every', (thisValue, args) {
        final function = callback(args, 'every');
        var all = true;
        consume(thisValue, (value, index) {
          if (!toBoolean(call2(function, undefined, value, index))) {
            all = false;
            return false;
          }
          return true;
        });
        return all;
      }, arity: 1);
      method(proto, 'find', (thisValue, args) {
        final function = callback(args, 'find');
        Object? found = undefined;
        consume(thisValue, (value, index) {
          if (toBoolean(call2(function, undefined, value, index))) {
            found = value;
            return false;
          }
          return true;
        });
        return found;
      }, arity: 1);
      method(proto, 'reduce', (thisValue, args) {
        final function = callback(args, 'reduce');
        var hasAccumulator = args.length > 1;
        Object? accumulator = argAt(args, 1);
        consume(thisValue, (value, index) {
          if (!hasAccumulator) {
            accumulator = value;
            hasAccumulator = true;
            return true;
          }
          accumulator = call3(function, undefined, accumulator, value, index);
          return true;
        });
        if (!hasAccumulator) {
          throwError(
            'TypeError',
            'Reduce of empty iterator with no initial value',
          );
        }
        return accumulator;
      }, arity: 1);

      method1(constructor, 'from', (_, first) {
        final source = first;
        final method = switch (source) {
          final JsObject object => getProp(object, '@@iterator'),
          final String _ => getProp(source, '@@iterator'),
          _ => undefined,
        };
        final iterator = switch (method) {
          final JsFunction function => callFunction(function, source, const []),
          _ => source,
        };
        if (iterator is! JsObject) {
          throwError(
            'TypeError',
            '${inspect(source, top: false)} is not an object',
          );
        }
        if (_inherits(iterator, proto)) return iterator;
        return helper(iterator, (next, close) {
          return makeNative('', (_, _) => next());
        });
      }, arity: 1);
    });
  }

  bool _inherits(JsObject object, JsObject proto) {
    var cursor = object.proto;
    while (cursor != null) {
      if (identical(cursor, proto)) return true;
      cursor = cursor.proto;
    }
    return false;
  }

  // ───────────── Set methods ─────────────

  void _installSetMethods() {
    final setConstructor = globalObject.lookup('Set');
    if (setConstructor is! JsObject) return;
    final setProto = setConstructor.lookup('prototype');
    if (setProto is! JsObject) return;
    fillOnFirstUse([setProto], () {
      List<Object?> own(Object? set) => listFromIterable(set);

      /// The elements of a set-like [other] and a membership test for it.
      (List<Object?>, bool Function(Object?)) setLike(Object? other) {
        if (other is! JsObject) {
          throwError('TypeError', 'The argument must be set-like');
        }
        final has = getProp(other, 'has');
        final keys = getProp(other, 'keys');
        if (has is! JsFunction || keys is! JsFunction) {
          throwError('TypeError', 'The argument must be set-like');
        }
        final iterator = callFunction(keys, other, const []);
        final next = _stepper(iterator);
        final items = <Object?>[];
        while (true) {
          final step = next();
          if (toBoolean(getProp(step, 'done'))) break;
          items.add(getProp(step, 'value'));
        }
        return (items, (value) => toBoolean(call1(has, other, value)));
      }

      Object? makeSet(Iterable<Object?> items) =>
          construct(setConstructor, [newArray(items.toList())]);

      bool contains(List<Object?> items, Object? value) =>
          items.any((item) => sameValueZero(item, value));

      method1(setProto, 'union', (thisValue, first) {
        final (items, _) = setLike(first);
        return makeSet([...own(thisValue), ...items]);
      }, arity: 1);
      method1(setProto, 'intersection', (thisValue, first) {
        final (_, has) = setLike(first);
        return makeSet(own(thisValue).where(has));
      }, arity: 1);
      method1(setProto, 'difference', (thisValue, first) {
        final (_, has) = setLike(first);
        return makeSet(own(thisValue).where((item) => !has(item)));
      }, arity: 1);
      method1(setProto, 'symmetricDifference', (thisValue, first) {
        final (items, has) = setLike(first);
        final mine = own(thisValue);
        return makeSet([
          ...mine.where((item) => !has(item)),
          ...items.where((item) => !contains(mine, item)),
        ]);
      }, arity: 1);
      method1(setProto, 'isSubsetOf', (thisValue, first) {
        final (_, has) = setLike(first);
        return own(thisValue).every(has);
      }, arity: 1);
      method1(setProto, 'isSupersetOf', (thisValue, first) {
        final (items, _) = setLike(first);
        final mine = own(thisValue);
        return items.every((item) => contains(mine, item));
      }, arity: 1);
      method1(setProto, 'isDisjointFrom', (thisValue, first) {
        final (_, has) = setLike(first);
        return !own(thisValue).any(has);
      }, arity: 1);
    });
  }

  // ───────────── statics ─────────────

  void _installStatics() {
    final error = globalObject.lookup('Error');
    if (error is JsObject) {
      method1(error, 'captureStackTrace', (_, first) {
        final target = first;
        if (target is! JsObject) return undefined;
        final name = toStringValue(getProp(target, 'name'));
        final message = toStringValue(getProp(target, 'message'));
        final head = switch ((name.isEmpty, message.isEmpty)) {
          (true, _) => message,
          (false, true) => name,
          _ => '$name: $message',
        };
        target.put('stack', '$head${stackTrace()}');
        target.nonEnumerable = {...?target.nonEnumerable, 'stack'};
        return undefined;
      }, arity: 2);
    }
    final array = globalObject.lookup('Array');
    if (array is JsObject) {
      method2(array, 'fromAsync', (_, first, second) {
        final result = newPromise();
        final source = first;
        final mapper = second;
        final iteratorFactory = globalObject.lookup('*asyncIterator');
        try {
          final iterator = call1(iteratorFactory, undefined, source);
          final items = <Object?>[];
          void step() {
            final next = getProp(iterator, 'next');
            final pending = promiseResolveValue(
              callFunction(next, iterator, const []),
            );
            promiseThen(
              pending,
              makeNative('', (_, values) {
                final record = argAt(values, 0);
                if (toBoolean(getProp(record, 'done'))) {
                  resolvePromise(result, newArray(items));
                  return undefined;
                }
                var value = getProp(record, 'value');
                if (mapper is JsFunction) {
                  value = call2(mapper, undefined, value, items.length);
                }
                items.add(value);
                step();
                return undefined;
              }),
              makeNative('', (_, reasons) {
                rejectPromise(result, argAt(reasons, 0));
                return undefined;
              }),
            );
          }

          step();
        } on JsThrow catch (thrown) {
          rejectPromise(result, thrown.value);
        }
        return result;
      }, arity: 1);
    }
    final promise = globalObject.lookup('Promise');
    if (promise is JsObject) {
      method(promise, 'try', (_, args) {
        final function = argAt(args, 0);
        final result = newPromise();
        try {
          final value = switch (function) {
            final JsFunction callable => callFunction(
              callable,
              undefined,
              args.skip(1).toList(),
            ),
            _ => throwError('TypeError', 'Promise.try requires a function'),
          };
          resolvePromise(result, value);
        } on JsThrow catch (thrown) {
          rejectPromise(result, thrown.value);
        }
        return result;
      }, arity: 1);
    }
  }
}
