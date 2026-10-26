import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/inspect.dart';
import 'package:fluffy_js/src/builtins/proxy.dart';
import 'package:fluffy_js/src/builtins/structured_clone.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/lexer/token.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/rope.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension CoreBuiltins on Interpreter {
  void installCore() {
    _installObject();
    _installFunction();
    _installErrors();
    _installBoolean();
    _installSymbol();
    _installMath();
    _installConsole();
    _installGlobals();
  }

  // ───────────── Object ─────────────

  void _installObject() {
    final constructor = defineConstructor(
      'Object',
      objectProto,
      (_, args) {
        final value = argAt(args, 0);
        if (isNullish(value)) return newObject();
        return toObject(value);
      },
      (args, target) {
        final value = argAt(args, 0);
        if (isNullish(value)) {
          return JsObject(prototypeFor(target, objectProto));
        }
        return toObject(value);
      },
      arity: 1,
      call1: (_, value) => switch (isNullish(value)) {
        true => newObject(),
        false => toObject(value),
      },
    );
    method1(constructor, 'keys', (_, first) {
      final target = toObject(first);
      return arrayOf(target.ownKeys());
    }, arity: 1);
    method1(constructor, 'values', (_, first) {
      final target = toObject(first);
      return arrayOf([
        for (final key in target.ownKeys()) getProp(target, key),
      ]);
    }, arity: 1);
    method1(constructor, 'entries', (_, first) {
      final target = toObject(first);
      return arrayOf([
        for (final key in target.ownKeys())
          newArray([key, getProp(target, key)]),
      ]);
    }, arity: 1);
    method(constructor, 'assign', (_, args) {
      final target = toObject(argAt(args, 0));
      for (final source in args.skip(1)) {
        if (isNullish(source)) continue;
        final from = toObject(source);
        for (final key in from.ownKeys()) {
          setProp(target, key, getProp(from, key));
        }
        for (final key in from.rawKeys) {
          if (!key.startsWith('@@')) continue;
          setProp(target, key, getProp(from, key));
        }
      }
      return target;
    }, arity: 2);
    method1(constructor, 'freeze', (_, first) {
      final target = first;
      if (target is JsObject) {
        target.frozen = true;
        target.extensible = false;
      }
      return target;
    }, arity: 1);
    bool hasNoOwnProperties(JsObject target) =>
        target.hasNoRawProperties &&
        (target is! JsArray || target.list.isEmpty);
    method1(constructor, 'isFrozen', (_, first) {
      final target = first;
      if (target is! JsObject) return true;
      return target.frozen ||
          (!target.extensible && hasNoOwnProperties(target));
    }, arity: 1);
    method1(constructor, 'seal', (_, first) {
      final target = first;
      if (target is JsObject) {
        target.sealed = true;
        target.extensible = false;
      }
      return target;
    }, arity: 1);
    method1(constructor, 'isSealed', (_, first) {
      final target = first;
      if (target is! JsObject) return true;
      final locked = target.frozen || target.sealed;
      return locked || (!target.extensible && hasNoOwnProperties(target));
    }, arity: 1);
    method1(constructor, 'preventExtensions', (_, first) {
      final target = first;
      if (target is JsObject) target.extensible = false;
      return target;
    }, arity: 1);
    method1(constructor, 'isExtensible', (_, first) {
      final target = first;
      return target is JsObject && target.extensible;
    }, arity: 1);
    method2(constructor, 'create', (_, first, second) {
      final proto = first;
      final object = JsObject(switch (proto) {
        final JsObject parent => parent,
        _ => null,
      });
      final properties = second;
      if (properties is JsObject) {
        for (final key in properties.ownKeys()) {
          _defineProperty(object, key, getProp(properties, key));
        }
      }
      return object;
    }, arity: 2);
    method1(constructor, 'getPrototypeOf', (_, first) {
      final target = first;
      return switch (target) {
        final JsObject object => object.proto,
        String() => stringProto,
        num() => numberProto,
        bool() => booleanProto,
        _ => null,
      };
    }, arity: 1);
    method2(constructor, 'setPrototypeOf', (_, first, second) {
      final target = first;
      final proto = second;
      if (target is JsObject) {
        target.proto = switch (proto) {
          final JsObject parent => parent,
          _ => null,
        };
      }
      return target;
    }, arity: 2);
    method(constructor, 'defineProperty', (_, args) {
      final target = argAt(args, 0);
      if (target is! JsObject) {
        throwError('TypeError', 'Object.defineProperty called on non-object');
      }
      _defineProperty(target, toPropertyKey(argAt(args, 1)), argAt(args, 2));
      return target;
    }, arity: 3);
    method2(constructor, 'defineProperties', (_, first, second) {
      final target = first;
      final properties = second;
      if (target is JsObject && properties is JsObject) {
        for (final key in properties.ownKeys()) {
          _defineProperty(target, key, getProp(properties, key));
        }
      }
      return target;
    }, arity: 2);
    method1(constructor, 'getOwnPropertySymbols', (_, first) {
      final target = first;
      if (target is! JsObject) return newArray();
      return arrayOf([
        for (final key in target.rawKeys)
          if (key.startsWith('@@') && symbolsByKey[key] != null)
            symbolsByKey[key],
      ]);
    }, arity: 1);
    method1(constructor, 'getOwnPropertyNames', (_, first) {
      final target = toObject(first);
      final names = <String>[...target.ownKeys()];
      for (final key in target.rawKeys) {
        if (!names.contains(key) &&
            !key.startsWith('\u0000') &&
            !key.startsWith('@@')) {
          names.add(key);
        }
      }
      final hasLength = target is JsArray || target.hasOwn('length');
      if (hasLength && !names.contains('length')) names.add('length');
      if (target is JsFunction) {
        if (!names.contains('name')) names.add('name');
        final hasPrototype = target.hasOwn('prototype');
        if (hasPrototype && !names.contains('prototype')) {
          names.add('prototype');
        }
      }
      return arrayOf(names);
    }, arity: 1);
    method2(constructor, 'getOwnPropertyDescriptor', (_, first, second) {
      final target = switch (first) {
        final JsObject object => object,
        final Object? other when isNullish(other) => null,
        final Object? other => toObject(other),
      };
      final key = toPropertyKey(second);
      if (target == null || !target.hasOwn(key)) return undefined;
      final descriptor = newObject();
      final raw = target.lookup(key);
      final isBuiltinLength =
          key == 'length' && (target is JsArray || target is JsHostObject);
      final isStringIndex =
          target is JsHostObject && target.data is String && key != 'length';
      final writable =
          !target.frozen &&
          !(target.readOnly?.contains(key) ?? false) &&
          !isStringIndex &&
          !(isBuiltinLength && target is JsHostObject);
      switch (raw) {
        case final RopeProperty held:
          descriptor.put('value', held.rope.flatten());
          descriptor.put('writable', writable);
        case final Accessor accessor:
          descriptor.put('get', accessor.getter ?? undefined);
          descriptor.put('set', accessor.setter ?? undefined);
        default:
          descriptor.put('value', raw);
          descriptor.put('writable', writable);
      }
      descriptor.put(
        'enumerable',
        !isBuiltinLength && !(target.nonEnumerable?.contains(key) ?? false),
      );
      descriptor.put(
        'configurable',
        !target.frozen &&
            !target.sealed &&
            !isBuiltinLength &&
            !isStringIndex &&
            !(target.fixed?.contains(key) ?? false),
      );
      return descriptor;
    }, arity: 2);
    method1(constructor, 'getOwnPropertyDescriptors', (_, first) {
      final target = first;
      final result = newObject();
      if (target is! JsObject) return result;
      final describe = getProp(constructor, 'getOwnPropertyDescriptor');
      final names = <String>[...target.ownKeys()];
      for (final key in target.rawKeys) {
        if (!names.contains(key) && !key.startsWith('\u0000')) names.add(key);
      }
      for (final key in names) {
        final descriptor = call2(describe, undefined, target, key);
        if (descriptor is JsObject) result.put(key, descriptor);
      }
      return result;
    }, arity: 1);
    method2(constructor, 'groupBy', (_, first, second) {
      final result = JsObject(null);
      final callback = second;
      if (callback is! JsFunction) {
        throwError('TypeError', 'callback is not a function');
      }
      var index = 0;
      for (final item in listFromIterable(first)) {
        final key = toPropertyKey(
          call2(callback, undefined, item, index++),
        );
        final bucket = result.lookup(key);
        switch (bucket) {
          case final JsArray list:
            list.list.add(item);
          default:
            result.put(key, newArray([item]));
        }
      }
      return result;
    }, arity: 2);
    method1(constructor, 'fromEntries', (_, first) {
      final result = newObject();
      for (final entry in iterableToList(first)) {
        result.put(toPropertyKey(getElem(entry, 0)), getElem(entry, 1));
      }
      return result;
    }, arity: 1);
    method2(constructor, 'is', (_, first, second) {
      final a = first;
      final b = second;
      if (a is num && b is num) {
        if (a.isNaN && b.isNaN) return true;
        if (a == 0 && b == 0) return a.isNegative == b.isNegative;
        return a == b;
      }
      return strictEquals(a, b);
    }, arity: 2);

    bool isStringIndex(String text, String key) {
      final index = int.tryParse(key) ?? -1;
      return index >= 0 && index < text.length && '$index' == key;
    }

    method1(objectProto, 'hasOwnProperty', (thisValue, first) {
      final key = toPropertyKey(first);
      if (thisValue is String) {
        return key == 'length' || isStringIndex(thisValue, key);
      }
      return toObject(thisValue).hasOwn(key);
    }, arity: 1);
    method2(constructor, 'hasOwn', (_, first, second) {
      final target = toObject(first);
      return target.hasOwn(toPropertyKey(second));
    }, arity: 2);
    method1(objectProto, 'isPrototypeOf', (thisValue, first) {
      final value = first;
      if (value is! JsObject) return false;
      final self = toObject(thisValue);
      JsObject? cursor = value.proto;
      while (cursor != null) {
        if (identical(cursor, self)) return true;
        cursor = cursor.proto;
      }
      return false;
    }, arity: 1);
    method1(objectProto, 'propertyIsEnumerable', (thisValue, first) {
      final key = toPropertyKey(first);
      if (thisValue is String) return isStringIndex(thisValue, key);
      final self = toObject(thisValue);
      return self.hasOwn(key) && !(self.nonEnumerable?.contains(key) ?? false);
    }, arity: 1);
    method(objectProto, 'toString', (thisValue, _) {
      if (identical(thisValue, undefined)) return '[object Undefined]';
      if (thisValue == null) return '[object Null]';
      final className = switch (thisValue) {
        final JsObject object => switch (getProp(object, '@@toStringTag')) {
          final String tag => tag,
          _ => object.className,
        },
        String() => 'String',
        num() => 'Number',
        bool() => 'Boolean',
        BigInt() => 'BigInt',
        JsSymbol() => 'Symbol',
        _ => 'Object',
      };
      return '[object $className]';
    });
    method(
      objectProto,
      'toLocaleString',
      (thisValue, _) => toStringValue(toObject(thisValue)),
    );
    method(objectProto, 'valueOf', (thisValue, _) => toObject(thisValue));
    objectProto.put(
      '__proto__',
      Accessor(
        getter: makeNative(
          'get __proto__',
          (thisValue, _) => toObject(thisValue).proto,
        ),
        setter: makeNative('set __proto__', (thisValue, args) {
          if (thisValue == null || identical(thisValue, undefined)) {
            throwError(
              'TypeError',
              'set __proto__ called on null or undefined',
            );
          }
          if (thisValue is JsObject) {
            final proto = argAt(args, 0);
            thisValue.proto = switch (proto) {
              final JsObject parent => parent,
              _ => null,
            };
          }
          return undefined;
        }),
      ),
    );
    objectProto.nonEnumerable = {'__proto__'};
    for (final isGetter in const [true, false]) {
      final label = switch (isGetter) {
        true => 'Getter',
        false => 'Setter',
      };
      method2(objectProto, '__define${label}__', (thisValue, first, second) {
        final handler = second;
        if (handler is! JsFunction) {
          throwError(
            'TypeError',
            'Object.prototype.__define${label}__: Expecting function',
          );
        }
        final target = toObject(thisValue);
        final key = toPropertyKey(first);
        final current = target.rawOwn(key);
        final base = switch (current) {
          final Accessor existing when existing is! RopeProperty => existing,
          _ => Accessor(),
        };
        switch (isGetter) {
          case true:
            base.getter = handler;
          case false:
            base.setter = handler;
        }
        target.put(key, base);
        return undefined;
      }, arity: 2);
      method1(objectProto, '__lookup${label}__', (thisValue, first) {
        final key = toPropertyKey(first);
        JsObject? cursor = toObject(thisValue);
        while (cursor != null) {
          final raw = cursor.rawOwn(key);
          if (raw is Accessor && raw is! RopeProperty) {
            final found = switch (isGetter) {
              true => raw.getter,
              false => raw.setter,
            };
            return found ?? undefined;
          }
          if (cursor.hasOwn(key)) return undefined;
          cursor = cursor.proto;
        }
        return undefined;
      }, arity: 1);
    }
  }

  void _defineProperty(JsObject target, String key, Object? descriptorValue) {
    if (descriptorValue is! JsObject) {
      throwError('TypeError', 'Property description must be an object');
    }
    final descriptor = descriptorValue;
    switch (target) {
      case JsProxy(:final core) || JsProxyFunction(:final core):
        core.defineProperty(key, descriptor);
        return;
      default:
        break;
    }
    final existed = target.hasOwn(key);
    if (!existed && (!target.extensible || target.frozen)) {
      throwError(
        'TypeError',
        'Cannot define property $key, object is not extensible',
      );
    }
    final getter = descriptor.lookup('get');
    final setter = descriptor.lookup('set');
    final value = descriptor.lookup('value');
    final writable = descriptor.lookup('writable');
    final enumerable = descriptor.lookup('enumerable');
    final configurable = descriptor.lookup('configurable');
    final isAccessor =
        !identical(getter, missing) || !identical(setter, missing);
    final isData = !identical(value, missing) || !identical(writable, missing);
    if (isAccessor && isData) {
      throwError(
        'TypeError',
        'Invalid property descriptor. Cannot both specify accessors and a '
            'value or writable attribute',
      );
    }
    for (final accessorPart in [getter, setter]) {
      if (!identical(accessorPart, missing) &&
          accessorPart is! JsFunction &&
          !identical(accessorPart, undefined)) {
        throwError('TypeError', 'Getter must be a function');
      }
    }
    final current = target.rawOwn(key);
    final currentIsAccessor = current is Accessor && current is! RopeProperty;
    final isLocked =
        existed &&
        (target.frozen ||
            target.sealed ||
            (target.fixed?.contains(key) ?? false));
    final currentWritable =
        !target.frozen && !(target.readOnly?.contains(key) ?? false);
    final currentEnumerable = !(target.nonEnumerable?.contains(key) ?? false);
    if (isLocked) {
      final changesKind =
          (isAccessor && !currentIsAccessor) || (isData && currentIsAccessor);
      final changesEnumerable =
          !identical(enumerable, missing) &&
          toBoolean(enumerable) != currentEnumerable;
      final makesConfigurable =
          !identical(configurable, missing) && toBoolean(configurable);
      final rewritesData =
          !currentIsAccessor &&
          !currentWritable &&
          ((!identical(writable, missing) && toBoolean(writable)) ||
              (!identical(value, missing) && !_sameValue(value, current)));
      final rewritesAccessor =
          currentIsAccessor &&
          ((!identical(getter, missing) &&
                  !identical(_orNull(getter), current.getter)) ||
              (!identical(setter, missing) &&
                  !identical(_orNull(setter), current.setter)));
      if (changesKind ||
          changesEnumerable ||
          makesConfigurable ||
          rewritesData ||
          rewritesAccessor) {
        throwError('TypeError', 'Cannot redefine property: $key');
      }
    }
    // A descriptor of flags alone changes only those flags of the property
    // that is there, accessor or data.
    final keepsAccessor = !isAccessor && !isData && currentIsAccessor;
    if (isAccessor || keepsAccessor) {
      final base = switch (current) {
        final Accessor existing when currentIsAccessor => existing,
        _ => Accessor(),
      };
      target.put(
        key,
        Accessor(
          getter: switch (getter) {
            final JsFunction function => function,
            _ when identical(getter, missing) => base.getter,
            _ => null,
          },
          setter: switch (setter) {
            final JsFunction function => function,
            _ when identical(setter, missing) => base.setter,
            _ => null,
          },
        ),
      );
      target.readOnly?.remove(key);
    } else {
      if (!identical(value, missing)) {
        target.put(key, value);
      } else if (!existed || currentIsAccessor) {
        target.put(key, undefined);
      }
      final becomesReadOnly = switch (writable) {
        final Object? flag when identical(flag, missing) =>
          !existed || currentIsAccessor || !currentWritable,
        final flag => !toBoolean(flag),
      };
      if (becomesReadOnly) {
        target.readOnly = {...?target.readOnly, key};
      } else {
        target.readOnly?.remove(key);
      }
    }
    final becomesEnumerable = switch (enumerable) {
      final Object? flag when identical(flag, missing) =>
        existed && currentEnumerable,
      final flag => toBoolean(flag),
    };
    if (becomesEnumerable) {
      final hidden = target.nonEnumerable;
      if (hidden != null && hidden.contains(key)) {
        target.nonEnumerable = {...hidden}..remove(key);
      }
    } else {
      target.nonEnumerable = {...?target.nonEnumerable, key};
    }
    final becomesFixed = switch (configurable) {
      final Object? flag when identical(flag, missing) => !existed || isLocked,
      final flag => !toBoolean(flag),
    };
    if (becomesFixed) {
      target.fixed = {...?target.fixed, key};
    } else {
      target.fixed?.remove(key);
    }
  }

  Object? _orNull(Object? value) => switch (identical(value, undefined)) {
    true => null,
    false => value,
  };

  bool _sameValue(Object? a, Object? b) {
    if (a is num && b is num) {
      if (a.isNaN && b.isNaN) return true;
      if (a == 0 && b == 0) return a.isNegative == b.isNegative;
      return a == b;
    }
    return strictEquals(a, b);
  }

  // ───────────── Function ─────────────

  void _installFunction() {
    // `new Function(a, b, body)` compiles in the global scope.
    Object? create(List<Object?> args, [String keyword = 'function']) {
      ensureStringCompiles();
      final params = [
        for (var index = 0; index < args.length - 1; index++)
          toStringValue(args[index]),
      ].join(',');
      final body = switch (args.isEmpty) {
        true => '',
        false => toStringValue(args.last),
      };
      try {
        runScript(
          'globalThis.__fluffyFunction = ($keyword anonymous($params\n) '
          '{\n$body\n});',
          lazy: false,
        );
      } on JsSyntaxError catch (error) {
        throwError('SyntaxError', error.message);
      }
      final made = getProp(globalObject, '__fluffyFunction');
      globalObject.put('__fluffyFunction', undefined);
      return made;
    }

    final constructor = defineConstructor(
      'Function',
      functionProto,
      (_, args) => create(args),
      (args, _) => create(args),
      arity: 1,
    );
    constructor.proto = functionProto;

    // `AsyncFunction` and its siblings are reachable only through the
    // prototype of such a function: `Object.getPrototypeOf(async () => {})`.
    void kind(String name, String keyword, JsObject proto) {
      final made = makeNative(
        name,
        (_, args) => create(args, keyword),
        arity: 1,
        construct: (args, _) => create(args, keyword),
      );
      made.proto = constructor;
      made.put('prototype', proto);
      made.nonEnumerable = prototypeHiddenKeys;
      proto
        ..put('constructor', made)
        ..put('@@toStringTag', name)
        ..nonEnumerable = {'constructor', '@@toStringTag'};
    }

    generatorFunctionProto.put('prototype', generatorProto);
    asyncGeneratorFunctionProto.put('prototype', asyncGeneratorProto);
    kind('AsyncFunction', 'async function', asyncFunctionProto);
    kind('GeneratorFunction', 'function*', generatorFunctionProto);
    kind(
      'AsyncGeneratorFunction',
      'async function*',
      asyncGeneratorFunctionProto,
    );
    method(functionProto, 'call', (thisValue, args) {
      return callFunction(thisValue, argAt(args, 0), args.skip(1).toList());
    }, arity: 1);
    method2(functionProto, 'apply', (thisValue, first, second) {
      final list = second;
      return callFunction(thisValue, first, switch (list) {
        null => <Object?>[],
        final JsObject object => List<Object?>.of(listFrom(object)),
        _ => <Object?>[],
      });
    }, arity: 2);
    for (final (name, kind) in const [
      ('call', LoopKind.call),
      ('apply', LoopKind.apply),
    ]) {
      afterFill(functionProto, () {
        if (functionProto.lookup(name) case final NativeFunction native) {
          native.loopKind = kind;
        }
      });
    }
    method(functionProto, 'bind', (thisValue, args) {
      if (thisValue is! JsFunction) {
        throwError('TypeError', 'Bind must be called on a function');
      }
      return BoundFunction(
        functionProto,
        thisValue,
        argAt(args, 0),
        args.skip(1).toList(),
      );
    }, arity: 1);
    method(functionProto, 'toString', (thisValue, _) {
      if (thisValue is JsClosure) {
        final source = thisValue.template.source;
        if (source.isNotEmpty) return source;
        return 'function ${thisValue.name}() { [code] }';
      }
      if (thisValue is JsFunction) {
        return 'function ${thisValue.name}() { [native code] }';
      }
      throwError(
        'TypeError',
        'Function.prototype.toString requires a function',
      );
    });
  }

  // ───────────── errors ─────────────

  void _installErrors() {
    errorProto.put('name', 'Error');
    errorProto.put('message', '');
    method(errorProto, 'toString', (thisValue, _) {
      final name = toStringValue(getProp(thisValue, 'name'));
      final message = toStringValue(getProp(thisValue, 'message'));
      if (message.isEmpty) return name;
      if (name.isEmpty) return message;
      return '$name: $message';
    });
    errorProtos['Error'] = errorProto;
    final base = _errorConstructor('Error', errorProto);
    for (final name in const [
      'TypeError',
      'RangeError',
      'SyntaxError',
      'ReferenceError',
      'EvalError',
      'URIError',
    ]) {
      final proto = JsObject(errorProto)..hidesFromEnumeration = true;
      proto.put('name', name);
      proto.put('message', '');
      errorProtos[name] = proto;
      final constructor = _errorConstructor(name, proto);
      constructor.proto = base;
    }
    method(base, 'captureStackTrace', (_, _) => undefined);
    base.put('stackTraceLimit', 10);
    method1(
      base,
      'isError',
      (_, first) => first is JsErrorObject,
      arity: 1,
    );
  }

  NativeFunction _errorConstructor(String name, JsObject proto) {
    JsErrorObject build(List<Object?> args, JsObject newTarget) {
      final error = JsErrorObject(prototypeFor(newTarget, proto));
      final message = argAt(args, 0);
      if (!identical(message, undefined)) {
        error.put('message', toStringValue(message));
      }
      final options = argAt(args, 1);
      if (options is JsObject && options.hasOwn('cause')) {
        error.put('cause', getProp(options, 'cause'));
      }
      final shown = toStringValue(getProp(error, 'name'));
      final text = toStringValue(getProp(error, 'message'));
      error.put('stack', switch (text.isEmpty) {
        true => '$shown${stackTrace()}',
        false => '$shown: $text${stackTrace()}',
      });
      error.nonEnumerable = errorHiddenKeys;
      return error;
    }

    late final NativeFunction constructor;
    constructor = defineConstructor(
      name,
      proto,
      (_, args) => build(args, constructor),
      build,
      arity: 1,
    );
    return constructor;
  }

  // ───────────── Boolean, Symbol ─────────────

  void _installBoolean() {
    defineConstructor(
      'Boolean',
      booleanProto,
      (_, args) => toBoolean(argAt(args, 0)),
      (args, target) => JsHostObject(
        prototypeFor(target, booleanProto),
        toBoolean(argAt(args, 0)),
        kind: 'Boolean',
      ),
      arity: 1,
    );
    method(
      booleanProto,
      'toString',
      (thisValue, _) => toStringValue(_unwrap(thisValue)),
    );
    method(booleanProto, 'valueOf', (thisValue, _) => _unwrap(thisValue));
  }

  Object? _unwrap(Object? value) => switch (value) {
    JsHostObject() => value.data,
    _ => value,
  };

  void _installSymbol() {
    final symbol = defineConstructor(
      'Symbol',
      symbolProto,
      (_, args) {
        final description = switch (argAt(args, 0)) {
          final Object? v when identical(v, undefined) => null,
          final v => toStringValue(v),
        };
        return symbolFor(description);
      },
      (_, _) => throwError('TypeError', 'Symbol is not a constructor'),
    );
    for (final name in const [
      'iterator',
      'asyncIterator',
      'hasInstance',
      'toPrimitive',
      'toStringTag',
      'species',
      'isConcatSpreadable',
      'match',
      'matchAll',
      'replace',
      'search',
      'split',
      'unscopables',
    ]) {
      symbol.put(name, symbolFor('Symbol.$name', key: '@@$name'));
    }
    final registered = <String, JsSymbol>{};
    method1(symbol, 'for', (_, first) {
      final text = toStringValue(first);
      return registered.putIfAbsent(
        text,
        () => symbolFor(text, key: '@@for:$text'),
      );
    }, arity: 1);
    method1(symbol, 'keyFor', (_, first) {
      final value = first;
      if (value is! JsSymbol) {
        throwError('TypeError', '${describe(value)} is not a symbol');
      }
      for (final entry in registered.entries) {
        if (identical(entry.value, value)) return entry.key;
      }
      return undefined;
    }, arity: 1);
    JsSymbol thisSymbol(Object? value) => switch (value) {
      final JsSymbol found => found,
      JsHostObject(data: final JsSymbol found) => found,
      _ => throwError('TypeError', 'Receiver is not a symbol'),
    };
    method(
      symbolProto,
      'toString',
      (thisValue, _) => thisSymbol(thisValue).toString(),
    );
    method(symbolProto, 'valueOf', (thisValue, _) => thisSymbol(thisValue));
    accessor(
      symbolProto,
      'description',
      (thisValue, _) => thisSymbol(thisValue).description ?? undefined,
    );
    method(
      symbolProto,
      '@@toPrimitive',
      (thisValue, _) => thisSymbol(thisValue),
    );
    symbolProto.put('@@toStringTag', 'Symbol');
  }

  // ───────────── Math ─────────────

  void _installMath() {
    final mathObject = newObject();
    globalObject.put('Math', mathObject);
    mathObject.put('PI', math.pi);
    mathObject.put('E', math.e);
    mathObject.put('LN2', math.ln2);
    mathObject.put('LN10', math.ln10);
    mathObject.put('LOG2E', math.log2e);
    mathObject.put('LOG10E', math.log10e);
    mathObject.put('SQRT2', math.sqrt2);
    mathObject.put('SQRT1_2', math.sqrt1_2);
    mathObject.put('@@toStringTag', 'Math');
    final random = math.Random();

    void unary(String name, num Function(double) function) {
      method1(mathObject, name, (_, argument) {
        final value = switch (argument) {
          final double number => number,
          _ => toNumber(argument).toDouble(),
        };
        return _normalize(function(value));
      }, arity: 1);
    }

    unary('floor', (x) => x.isNaN || x.isInfinite ? x : x.floorToDouble());
    unary('ceil', (x) {
      if (x.isNaN || x.isInfinite) return x;
      final up = x.ceilToDouble();
      if (up == 0 && x < 0) return -0.0;
      return up;
    });
    unary('round', (x) {
      if (x.isNaN || x.isInfinite) return x;
      final down = x.floorToDouble();
      final rounded = switch (x - down >= 0.5) {
        true => down + 1,
        false => down,
      };
      if (rounded == 0 && (x < 0 || x.isNegative)) return -0.0;
      return rounded;
    });
    unary('trunc', (x) => x.isNaN || x.isInfinite ? x : x.truncateToDouble());
    unary('abs', (x) => x.abs());
    unary('sign', (x) {
      if (x.isNaN || x == 0) return x;
      return switch (x > 0) {
        true => 1,
        false => -1,
      };
    });
    unary('sqrt', (x) => x < 0 ? double.nan : math.sqrt(x));
    unary('cbrt', (x) {
      if (x.isNaN || x.isInfinite || x == 0) return x;
      final root = math.pow(x.abs(), 1 / 3).toDouble();
      final nearest = root.roundToDouble();
      final exact = nearest * nearest * nearest == x.abs();
      final magnitude = switch (exact) {
        true => nearest,
        false => root,
      };
      return switch (x < 0) {
        true => -magnitude,
        false => magnitude,
      };
    });
    unary('sin', math.sin);
    unary('cos', math.cos);
    unary('tan', math.tan);
    unary('asin', math.asin);
    unary('acos', math.acos);
    unary('atan', math.atan);
    unary('sinh', (x) {
      if (x == 0 || x.isNaN || x.isInfinite) return x;
      if (x.abs() < 1e-5) return x + x * x * x / 6;
      return (math.exp(x) - math.exp(-x)) / 2;
    });
    unary('cosh', (x) => (math.exp(x) + math.exp(-x)) / 2);
    unary('asinh', (x) {
      if (x == 0 || x.isNaN || x.isInfinite) return x;
      final magnitude = x.abs();
      final value = switch (magnitude < 1e-5) {
        true => magnitude - magnitude * magnitude * magnitude / 6,
        false => math.log(magnitude + math.sqrt(magnitude * magnitude + 1)),
      };
      return switch (x < 0) {
        true => -value,
        false => value,
      };
    });
    unary('acosh', (x) {
      if (x < 1 || x.isNaN) return double.nan;
      if (x.isInfinite) return x;
      return math.log(x + math.sqrt(x * x - 1));
    });
    unary('atanh', (x) {
      if (x.abs() > 1 || x.isNaN) return double.nan;
      if (x == 0) return x;
      if (x.abs() == 1) return x * double.infinity;
      return 0.5 * math.log((1 + x) / (1 - x));
    });
    unary(
      'tanh',
      (x) =>
          x.isInfinite ? x.sign : (math.exp(2 * x) - 1) / (math.exp(2 * x) + 1),
    );
    unary('exp', math.exp);
    unary('expm1', (x) {
      if (x == 0 || x.isNaN) return x;
      if (x.abs() < 1e-5) return x + x * x / 2 + x * x * x / 6;
      return math.exp(x) - 1;
    });
    unary('log', (x) => x < 0 ? double.nan : math.log(x));
    unary('log2', (x) {
      if (x < 0 || x.isNaN) return double.nan;
      final value = math.log(x) * math.log2e;
      return _exactLog(x, value, 2);
    });
    unary('log10', (x) {
      if (x < 0 || x.isNaN) return double.nan;
      final value = math.log(x) * math.log10e;
      return _exactLog(x, value, 10);
    });
    unary('log1p', (x) {
      if (x == 0 || x.isNaN) return x;
      if (x.abs() < 1e-5) return x - x * x / 2 + x * x * x / 3;
      return math.log(1 + x);
    });
    final single = Float32List(1);
    unary('fround', (x) {
      single[0] = x;
      return single[0];
    });
    unary('f16round', _roundToHalf);
    method2(
      mathObject,
      'atan2',
      (_, first, second) => math.atan2(
        toNumber(first).toDouble(),
        toNumber(second).toDouble(),
      ),
      arity: 2,
    );
    method2(
      mathObject,
      'pow',
      (_, first, second) => power(toNumber(first), toNumber(second)),
      arity: 2,
    );
    method(mathObject, 'random', (_, _) => random.nextDouble());
    method(mathObject, 'hypot', (_, args) {
      var sum = 0.0;
      for (final argument in args) {
        final value = toNumber(argument).toDouble();
        sum += value * value;
      }
      return _normalize(math.sqrt(sum));
    }, arity: 2);
    method(
      mathObject,
      'max',
      (_, args) {
        num result = double.negativeInfinity;
        for (final argument in args) {
          final value = toNumber(argument);
          if (value.isNaN) return double.nan;
          final tiesWithNegativeZero =
              value == 0 && result == 0 && result.isNegative;
          if (value > result || tiesWithNegativeZero) result = value;
        }
        return result;
      },
      arity: 2,
      call2: (_, a, b) => _extreme(toNumber(a), toNumber(b), true),
    );
    method(
      mathObject,
      'min',
      (_, args) {
        num result = double.infinity;
        for (final argument in args) {
          final value = toNumber(argument);
          if (value.isNaN) return double.nan;
          final tiesWithNegativeZero =
              value == 0 && result == 0 && value.isNegative;
          if (value < result || tiesWithNegativeZero) result = value;
        }
        return result;
      },
      arity: 2,
      call2: (_, a, b) => _extreme(toNumber(a), toNumber(b), false),
    );
    method1(mathObject, 'clz32', (_, first) {
      final value = toUint32(first);
      if (value == 0) return 32;
      return 32 - value.bitLength;
    }, arity: 1);
    method2(mathObject, 'imul', (_, first, second) {
      final product = toInt32(first) * toInt32(second);
      return toInt32(product);
    }, arity: 2);
  }

  /// `Math.max` (or `Math.min`) of two numbers.
  num _extreme(num first, num second, bool largest) {
    if (first is int && second is int) {
      final firstWins = switch (largest) {
        true => first > second,
        false => first < second,
      };
      return switch (firstWins) {
        true => first,
        false => second,
      };
    }
    if (first.isNaN || second.isNaN) return double.nan;
    if (first == second) {
      // Only zeros can tie while differing: the sign decides.
      final keepFirst = switch (largest) {
        true => !first.isNegative,
        false => first.isNegative,
      };
      return switch (keepFirst) {
        true => first,
        false => second,
      };
    }
    final firstWins = switch (largest) {
      true => first > second,
      false => first < second,
    };
    return switch (firstWins) {
      true => first,
      false => second,
    };
  }

  /// Snaps [value], a `log` estimate, to the whole exponent when [x] is
  /// exactly a power of [base].
  double _exactLog(double x, double value, int base) {
    final nearest = value.roundToDouble();
    if (nearest.isNaN || nearest.isInfinite) return value;
    if ((nearest - value).abs() > 1e-9) return value;
    if (math.pow(base.toDouble(), nearest) == x) return nearest;
    return value;
  }

  /// `Math.f16round`: the nearest IEEE half-precision value, ties to even.
  double _roundToHalf(double x) {
    if (x.isNaN || x.isInfinite || x == 0) return x;
    final magnitude = x.abs();
    if (magnitude >= 65520) return x * double.infinity;
    final exponent = switch (magnitude < 6.103515625e-5) {
      true => -14,
      false => (math.log(magnitude) / math.ln2).floor(),
    };
    var step = math.pow(2, exponent - 10).toDouble();
    // `log` can land one binade off at a boundary.
    if (magnitude / step >= 2048) step *= 2;
    final scaled = magnitude / step;
    var rounded = scaled.roundToDouble();
    final tie = (scaled - scaled.floorToDouble()) == 0.5;
    if (tie && rounded % 2 != 0) rounded -= 1;
    final value = rounded * step;
    return switch (x < 0) {
      true => -value,
      false => value,
    };
  }

  /// Integral doubles become ints so they print and compare cheaply.
  num _normalize(num value) {
    if (value is int) return value;
    final d = value.toDouble();
    if (d.isNaN || d.isInfinite) return d;
    if (d == d.truncateToDouble() && d.abs() < 9007199254740992) {
      if (d == 0 && d.isNegative) return -0.0;
      return d.toInt();
    }
    return d;
  }

  // ───────────── console ─────────────

  void _installConsole() {
    final console = newObject();
    globalObject.put('console', console);
    void log(String level) {
      method(console, level, (_, args) {
        onConsole?.call(level, formatLog(args));
        return undefined;
      });
    }

    for (final level in const [
      'log',
      'info',
      'warn',
      'error',
      'debug',
      'trace',
    ]) {
      log(level);
    }
    var groupDepth = 0;
    method(console, 'group', (_, args) {
      if (args.isNotEmpty) onConsole?.call('log', formatLog(args));
      groupDepth++;
      return undefined;
    });
    method(console, 'groupEnd', (_, _) {
      if (groupDepth > 0) groupDepth--;
      return undefined;
    });
    method(console, 'assert', (_, args) {
      if (!toBoolean(argAt(args, 0))) {
        onConsole?.call(
          'error',
          'Assertion failed${args.length > 1 ? ': ${formatLog(args.skip(1).toList())}' : ''}',
        );
      }
      return undefined;
    });
    method(console, 'table', (_, args) {
      onConsole?.call('log', formatLog(args));
      return undefined;
    });
    method(console, 'dir', (_, args) {
      onConsole?.call('log', formatLog(args));
      return undefined;
    });
    final timers = <String, DateTime>{};
    method(console, 'time', (_, args) {
      timers[toStringValue(switch (args.isEmpty) {
            true => 'default',
            false => args.first,
          })] =
          DateTime.now();
      return undefined;
    });
    method(console, 'timeEnd', (_, args) {
      final label = toStringValue(switch (args.isEmpty) {
        true => 'default',
        false => args.first,
      });
      final started = timers.remove(label);
      if (started != null) {
        final elapsed =
            DateTime.now().difference(started).inMicroseconds / 1000;
        onConsole?.call('log', '$label: ${elapsed.toStringAsFixed(3)}ms');
      }
      return undefined;
    });
    final counts = <String, int>{};
    method(console, 'count', (_, args) {
      final label = toStringValue(switch (args.isEmpty) {
        true => 'default',
        false => args.first,
      });
      counts[label] = (counts[label] ?? 0) + 1;
      onConsole?.call('log', '$label: ${counts[label]}');
      return undefined;
    });
    method(console, 'clear', (_, _) => undefined);
  }

  // ───────────── globals ─────────────

  void _installGlobals() {
    globalObject.put('globalThis', globalObject);
    globalObject.put('undefined', undefined);
    globalObject.put('NaN', double.nan);
    globalObject.put('Infinity', double.infinity);
    method1(
      globalObject,
      'isNaN',
      (_, first) => toNumber(first).isNaN,
      arity: 1,
    );
    method1(globalObject, 'isFinite', (_, first) {
      final value = toNumber(first);
      return !value.isNaN && !value.isInfinite;
    }, arity: 1);
    method1(globalObject, 'queueMicrotask', (_, first) {
      final callback = first;
      if (callback is! JsFunction) {
        throwError(
          'TypeError',
          "Failed to execute 'queueMicrotask' on 'Window': parameter 1 is not of type 'Function'.",
        );
      }
      microtasks.add(() => callFunction(callback, undefined, const []));
      return undefined;
    }, arity: 1);
    method2(globalObject, 'structuredClone', (_, first, second) {
      final options = second;
      final list = switch (options) {
        final JsObject bag => listFrom(getProp(bag, 'transfer')),
        _ => const <Object?>[],
      };
      return structuredCloneOf(
        first,
        transfer: [
          for (final item in list)
            if (item is JsArrayBuffer) item,
        ],
      );
    }, arity: 1);
    method1(
      globalObject,
      'encodeURIComponent',
      (_, first) => Uri.encodeComponent(toStringValue(first))
          .replaceAll('%21', '!')
          .replaceAll('%27', "'")
          .replaceAll('%28', '(')
          .replaceAll('%29', ')')
          .replaceAll('%2A', '*'),
      arity: 1,
    );
    method1(globalObject, 'escape', (_, first) {
      final text = toStringValue(first);
      final out = StringBuffer();
      const safe =
          'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
          '0123456789@*_+-./';
      for (final unit in text.codeUnits) {
        if (unit < 128 && safe.contains(String.fromCharCode(unit))) {
          out.writeCharCode(unit);
        } else if (unit < 256) {
          out.write('%${unit.toRadixString(16).toUpperCase().padLeft(2, '0')}');
        } else {
          out.write(
            '%u${unit.toRadixString(16).toUpperCase().padLeft(4, '0')}',
          );
        }
      }
      return out.toString();
    }, arity: 1);
    method1(globalObject, 'unescape', (_, first) {
      final text = toStringValue(first);
      return text.replaceAllMapped(
        RegExp(r'%u([0-9a-fA-F]{4})|%([0-9a-fA-F]{2})'),
        (match) => String.fromCharCode(
          int.parse(match.group(1) ?? match.group(2) ?? '0', radix: 16),
        ),
      );
    }, arity: 1);
    method1(globalObject, 'decodeURIComponent', (_, first) {
      try {
        return Uri.decodeComponent(toStringValue(first));
      } on ArgumentError {
        throwError('URIError', 'URI malformed');
      }
    }, arity: 1);
    method1(
      globalObject,
      'encodeURI',
      (_, first) => Uri.encodeFull(toStringValue(first)),
      arity: 1,
    );
    method1(globalObject, 'decodeURI', (_, first) {
      try {
        return Uri.decodeFull(toStringValue(first));
      } on ArgumentError {
        throwError('URIError', 'URI malformed');
      }
    }, arity: 1);
  }
}
