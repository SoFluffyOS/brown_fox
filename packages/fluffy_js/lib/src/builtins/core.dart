import 'dart:math' as math;

import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/inspect.dart';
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
    );
    method(constructor, 'keys', (_, args) {
      final target = argAt(args, 0);
      if (target is String) {
        return arrayOf([
          for (var index = 0; index < target.length; index++) '$index',
        ]);
      }
      return arrayOf(target is JsObject ? target.ownKeys() : const <String>[]);
    }, arity: 1);
    method(constructor, 'values', (_, args) {
      final target = argAt(args, 0);
      if (target is! JsObject) return newArray();
      return arrayOf([
        for (final key in target.ownKeys()) getProp(target, key),
      ]);
    }, arity: 1);
    method(constructor, 'entries', (_, args) {
      final target = argAt(args, 0);
      if (target is! JsObject) return newArray();
      return arrayOf([
        for (final key in target.ownKeys())
          newArray([key, getProp(target, key)]),
      ]);
    }, arity: 1);
    method(constructor, 'assign', (_, args) {
      final target = toObject(argAt(args, 0));
      for (final source in args.skip(1)) {
        if (source is JsObject) {
          for (final key in source.ownKeys()) {
            setProp(target, key, getProp(source, key));
          }
        }
      }
      return target;
    }, arity: 2);
    method(constructor, 'freeze', (_, args) {
      final target = argAt(args, 0);
      if (target is JsObject) {
        target.frozen = true;
        target.extensible = false;
      }
      return target;
    }, arity: 1);
    method(constructor, 'isFrozen', (_, args) {
      final target = argAt(args, 0);
      return target is! JsObject || target.frozen;
    }, arity: 1);
    method(constructor, 'seal', (_, args) {
      final target = argAt(args, 0);
      if (target is JsObject) target.extensible = false;
      return target;
    }, arity: 1);
    method(constructor, 'preventExtensions', (_, args) {
      final target = argAt(args, 0);
      if (target is JsObject) target.extensible = false;
      return target;
    }, arity: 1);
    method(constructor, 'isExtensible', (_, args) {
      final target = argAt(args, 0);
      return target is JsObject && target.extensible;
    }, arity: 1);
    method(constructor, 'create', (_, args) {
      final proto = argAt(args, 0);
      final object = JsObject(switch (proto) {
        final JsObject parent => parent,
        _ => null,
      });
      final properties = argAt(args, 1);
      if (properties is JsObject) {
        for (final key in properties.ownKeys()) {
          _defineProperty(object, key, getProp(properties, key));
        }
      }
      return object;
    }, arity: 2);
    method(constructor, 'getPrototypeOf', (_, args) {
      final target = argAt(args, 0);
      return switch (target) {
        final JsObject object => object.proto,
        String() => stringProto,
        num() => numberProto,
        bool() => booleanProto,
        _ => null,
      };
    }, arity: 1);
    method(constructor, 'setPrototypeOf', (_, args) {
      final target = argAt(args, 0);
      final proto = argAt(args, 1);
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
    method(constructor, 'defineProperties', (_, args) {
      final target = argAt(args, 0);
      final properties = argAt(args, 1);
      if (target is JsObject && properties is JsObject) {
        for (final key in properties.ownKeys()) {
          _defineProperty(target, key, getProp(properties, key));
        }
      }
      return target;
    }, arity: 2);
    method(constructor, 'getOwnPropertySymbols', (_, args) {
      final target = argAt(args, 0);
      if (target is! JsObject) return newArray();
      return arrayOf([
        for (final key in target.props?.keys ?? const <String>[])
          if (key.startsWith('@@') && symbolsByKey[key] != null)
            symbolsByKey[key],
      ]);
    }, arity: 1);
    method(constructor, 'getOwnPropertyNames', (_, args) {
      final target = argAt(args, 0);
      if (target is! JsObject) return newArray();
      final names = <String>[...target.ownKeys()];
      for (final key in target.props?.keys ?? const <String>[]) {
        if (!names.contains(key) &&
            !key.startsWith('\u0000') &&
            !key.startsWith('@@')) {
          names.add(key);
        }
      }
      if (target is JsArray) names.add('length');
      return arrayOf(names);
    }, arity: 1);
    method(constructor, 'getOwnPropertyDescriptor', (_, args) {
      final target = argAt(args, 0);
      final key = toPropertyKey(argAt(args, 1));
      if (target is! JsObject || !target.hasOwn(key)) return undefined;
      final descriptor = newObject();
      final raw = target.lookup(key);
      switch (raw) {
        case final RopeProperty held:
          descriptor.put('value', held.rope.flatten());
          descriptor.put('writable', !target.frozen);
        case final Accessor accessor:
          descriptor.put('get', accessor.getter ?? undefined);
          descriptor.put('set', accessor.setter ?? undefined);
        default:
          descriptor.put('value', raw);
          descriptor.put('writable', !target.frozen);
      }
      descriptor.put(
        'enumerable',
        !(target.nonEnumerable?.contains(key) ?? false),
      );
      descriptor.put('configurable', !target.frozen);
      return descriptor;
    }, arity: 2);
    method(constructor, 'getOwnPropertyDescriptors', (_, args) {
      final target = argAt(args, 0);
      final result = newObject();
      if (target is! JsObject) return result;
      final describe = getProp(constructor, 'getOwnPropertyDescriptor');
      final names = <String>[...target.ownKeys()];
      for (final key in target.props?.keys ?? const <String>[]) {
        if (!names.contains(key) && !key.startsWith('\u0000')) names.add(key);
      }
      for (final key in names) {
        final descriptor = callFunction(describe, undefined, [target, key]);
        if (descriptor is JsObject) result.put(key, descriptor);
      }
      return result;
    }, arity: 1);
    method(constructor, 'groupBy', (_, args) {
      final result = JsObject(null);
      final callback = argAt(args, 1);
      if (callback is! JsFunction) {
        throwError('TypeError', 'callback is not a function');
      }
      var index = 0;
      for (final item in listFromIterable(argAt(args, 0))) {
        final key = toPropertyKey(
          callFunction(callback, undefined, [item, index++]),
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
    method(constructor, 'fromEntries', (_, args) {
      final result = newObject();
      for (final entry in listFrom(argAt(args, 0))) {
        result.put(toPropertyKey(getElem(entry, 0)), getElem(entry, 1));
      }
      return result;
    }, arity: 1);
    method(constructor, 'is', (_, args) {
      final a = argAt(args, 0);
      final b = argAt(args, 1);
      if (a is num && b is num) {
        if (a.isNaN && b.isNaN) return true;
        if (a == 0 && b == 0) return a.isNegative == b.isNegative;
        return a == b;
      }
      return strictEquals(a, b);
    }, arity: 2);

    method(objectProto, 'hasOwnProperty', (thisValue, args) {
      final key = toPropertyKey(argAt(args, 0));
      if (thisValue is JsObject) return thisValue.hasOwn(key);
      if (thisValue is String) {
        return key == 'length' ||
            (int.tryParse(key) ?? -1) < thisValue.length &&
                (int.tryParse(key) ?? -1) >= 0;
      }
      return false;
    }, arity: 1);
    method(constructor, 'hasOwn', (_, args) {
      final target = argAt(args, 0);
      return target is JsObject && target.hasOwn(toPropertyKey(argAt(args, 1)));
    }, arity: 2);
    method(objectProto, 'isPrototypeOf', (thisValue, args) {
      final value = argAt(args, 0);
      if (value is! JsObject || thisValue is! JsObject) return false;
      JsObject? cursor = value.proto;
      while (cursor != null) {
        if (identical(cursor, thisValue)) return true;
        cursor = cursor.proto;
      }
      return false;
    }, arity: 1);
    method(objectProto, 'propertyIsEnumerable', (thisValue, args) {
      final key = toPropertyKey(argAt(args, 0));
      return thisValue is JsObject &&
          thisValue.hasOwn(key) &&
          !(thisValue.nonEnumerable?.contains(key) ?? false);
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
        _ => 'Object',
      };
      return '[object $className]';
    });
    method(
      objectProto,
      'toLocaleString',
      (thisValue, _) => toStringValue(thisValue),
    );
    method(objectProto, 'valueOf', (thisValue, _) => thisValue);
    objectProto.put(
      '__proto__',
      Accessor(
        getter: makeNative(
          'get __proto__',
          (thisValue, _) => thisValue is JsObject ? thisValue.proto : null,
        ),
        setter: makeNative('set __proto__', (thisValue, args) {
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
  }

  void _defineProperty(JsObject target, String key, Object? descriptorValue) {
    if (descriptorValue is! JsObject) {
      throwError('TypeError', 'Property description must be an object');
    }
    final descriptor = descriptorValue;
    final existed = target.hasOwn(key);
    final getter = descriptor.lookup('get');
    final setter = descriptor.lookup('set');
    if (getter is JsFunction || setter is JsFunction) {
      target.put(
        key,
        Accessor(
          getter: switch (getter) {
            final JsFunction function => function,
            _ => null,
          },
          setter: switch (setter) {
            final JsFunction function => function,
            _ => null,
          },
        ),
      );
    }
    final value = descriptor.lookup('value');
    if (!identical(value, missing)) target.put(key, value);
    if (!existed && !target.hasOwn(key)) target.put(key, undefined);
    final enumerable = descriptor.lookup('enumerable');
    if (!identical(enumerable, missing)) {
      if (toBoolean(enumerable)) {
        target.nonEnumerable?.remove(key);
      } else {
        target.nonEnumerable = {...?target.nonEnumerable, key};
      }
      return;
    }
    if (!existed) target.nonEnumerable = {...?target.nonEnumerable, key};
  }

  // ───────────── Function ─────────────

  void _installFunction() {
    // `new Function(a, b, body)` compiles in the global scope.
    Object? create(List<Object?> args, [String keyword = 'function']) {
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
      made.nonEnumerable = {'prototype'};
      proto
        ..put('constructor', made)
        ..put('@@toStringTag', name)
        ..nonEnumerable = {'constructor', '@@toStringTag'};
    }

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
    method(functionProto, 'apply', (thisValue, args) {
      final list = argAt(args, 1);
      return callFunction(thisValue, argAt(args, 0), switch (list) {
        null => <Object?>[],
        final JsObject object => List<Object?>.of(listFrom(object)),
        _ => <Object?>[],
      });
    }, arity: 2);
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
      error.nonEnumerable = {'message', 'stack', 'cause'};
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
    method(symbol, 'for', (_, args) {
      final text = toStringValue(argAt(args, 0));
      return registered.putIfAbsent(
        text,
        () => symbolFor(text, key: '@@for:$text'),
      );
    }, arity: 1);
    method(symbol, 'keyFor', (_, args) {
      final value = argAt(args, 0);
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
    final random = math.Random();

    void unary(String name, num Function(double) function) {
      method(mathObject, name, (_, args) {
        final value = toNumber(argAt(args, 0)).toDouble();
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
    unary(
      'cbrt',
      (x) => x < 0
          ? -math.pow(-x, 1 / 3).toDouble()
          : math.pow(x, 1 / 3).toDouble(),
    );
    unary('sin', math.sin);
    unary('cos', math.cos);
    unary('tan', math.tan);
    unary('asin', math.asin);
    unary('acos', math.acos);
    unary('atan', math.atan);
    unary('sinh', (x) => (math.exp(x) - math.exp(-x)) / 2);
    unary('cosh', (x) => (math.exp(x) + math.exp(-x)) / 2);
    unary(
      'tanh',
      (x) =>
          x.isInfinite ? x.sign : (math.exp(2 * x) - 1) / (math.exp(2 * x) + 1),
    );
    unary('exp', math.exp);
    unary('expm1', (x) => math.exp(x) - 1);
    unary('log', (x) => x < 0 ? double.nan : math.log(x));
    unary('log2', (x) => x < 0 ? double.nan : math.log(x) / math.ln2);
    unary('log10', (x) => x < 0 ? double.nan : math.log(x) / math.ln10);
    unary('log1p', (x) => math.log(1 + x));
    unary('fround', (x) => x);
    method(
      mathObject,
      'atan2',
      (_, args) => math.atan2(
        toNumber(argAt(args, 0)).toDouble(),
        toNumber(argAt(args, 1)).toDouble(),
      ),
      arity: 2,
    );
    method(
      mathObject,
      'pow',
      (_, args) => power(toNumber(argAt(args, 0)), toNumber(argAt(args, 1))),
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
    method(mathObject, 'max', (_, args) {
      num result = double.negativeInfinity;
      for (final argument in args) {
        final value = toNumber(argument);
        if (value.isNaN) return double.nan;
        if (value > result) result = value;
      }
      return result;
    }, arity: 2);
    method(mathObject, 'min', (_, args) {
      num result = double.infinity;
      for (final argument in args) {
        final value = toNumber(argument);
        if (value.isNaN) return double.nan;
        if (value < result) result = value;
      }
      return result;
    }, arity: 2);
    method(mathObject, 'clz32', (_, args) {
      final value = toUint32(argAt(args, 0));
      if (value == 0) return 32;
      return 32 - value.bitLength;
    }, arity: 1);
    method(mathObject, 'imul', (_, args) {
      final product = toInt32(argAt(args, 0)) * toInt32(argAt(args, 1));
      return toInt32(product);
    }, arity: 2);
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
    method(
      globalObject,
      'isNaN',
      (_, args) => toNumber(argAt(args, 0)).isNaN,
      arity: 1,
    );
    method(globalObject, 'isFinite', (_, args) {
      final value = toNumber(argAt(args, 0));
      return !value.isNaN && !value.isInfinite;
    }, arity: 1);
    method(globalObject, 'queueMicrotask', (_, args) {
      final callback = argAt(args, 0);
      microtasks.add(() => callFunction(callback, undefined, const []));
      return undefined;
    }, arity: 1);
    method(
      globalObject,
      'structuredClone',
      (_, args) => _clone(argAt(args, 0), <JsObject, JsObject>{}),
      arity: 1,
    );
    method(
      globalObject,
      'encodeURIComponent',
      (_, args) => Uri.encodeComponent(toStringValue(argAt(args, 0)))
          .replaceAll('%21', '!')
          .replaceAll('%27', "'")
          .replaceAll('%28', '(')
          .replaceAll('%29', ')')
          .replaceAll('%2A', '*'),
      arity: 1,
    );
    method(globalObject, 'escape', (_, args) {
      final text = toStringValue(argAt(args, 0));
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
    method(globalObject, 'unescape', (_, args) {
      final text = toStringValue(argAt(args, 0));
      return text.replaceAllMapped(
        RegExp(r'%u([0-9a-fA-F]{4})|%([0-9a-fA-F]{2})'),
        (match) => String.fromCharCode(
          int.parse(match.group(1) ?? match.group(2) ?? '0', radix: 16),
        ),
      );
    }, arity: 1);
    method(globalObject, 'decodeURIComponent', (_, args) {
      try {
        return Uri.decodeComponent(toStringValue(argAt(args, 0)));
      } on ArgumentError {
        throwError('URIError', 'URI malformed');
      }
    }, arity: 1);
    method(
      globalObject,
      'encodeURI',
      (_, args) => Uri.encodeFull(toStringValue(argAt(args, 0))),
      arity: 1,
    );
    method(globalObject, 'decodeURI', (_, args) {
      try {
        return Uri.decodeFull(toStringValue(argAt(args, 0)));
      } on ArgumentError {
        throwError('URIError', 'URI malformed');
      }
    }, arity: 1);
  }

  Object? _clone(Object? value, Map<JsObject, JsObject> seen) {
    if (value is! JsObject) return value;
    final existing = seen[value];
    if (existing != null) return existing;
    if (value is JsFunction) {
      throwError('DataCloneError', 'function could not be cloned');
    }
    if (value is JsArray) {
      final copy = newArray();
      seen[value] = copy;
      copy.hasHoles = value.hasHoles;
      for (final item in value.list) {
        copy.list.add(switch (identical(item, hole)) {
          true => hole,
          false => _clone(item, seen),
        });
      }
      return copy;
    }
    if (value is JsMap) {
      final copy = JsMap(value.proto);
      seen[value] = copy;
      value.entries.forEach(
        (key, entry) => copy.entries[_clone(key, seen)] = _clone(entry, seen),
      );
      return copy;
    }
    if (value is JsSet) {
      final copy = JsSet(value.proto);
      seen[value] = copy;
      for (final item in value.items) {
        copy.items.add(_clone(item, seen));
      }
      return copy;
    }
    if (value is JsDate) return JsDate(value.proto, value.millis);
    final copy = newObject();
    seen[value] = copy;
    for (final key in value.ownKeys()) {
      copy.put(key, _clone(getProp(value, key), seen));
    }
    return copy;
  }
}
