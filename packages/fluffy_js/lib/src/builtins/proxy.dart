import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What a proxy does, shared by object and function proxies: each operation
/// asks the handler for a trap and falls back to the target.
final class ProxyCore {
  ProxyCore(this.interpreter, this.target, JsObject this.handler);

  final Interpreter interpreter;
  final JsObject target;
  JsObject? handler;

  bool get revoked => handler == null;

  JsFunction? trap(String name) {
    final current = handler;
    if (current == null) {
      interpreter.throwError(
        'TypeError',
        "Cannot perform '$name' on a proxy that has been revoked",
      );
    }
    final found = interpreter.getProp(current, name);
    if (found is JsFunction) return found;
    if (isNullish(found)) return null;
    interpreter.throwError('TypeError', "proxy trap '$name' is not a function");
  }

  /// A key as a trap receives it: a symbol for symbol keys.
  Object? keyValue(String key) {
    if (key.startsWith('@@')) return interpreter.symbolsByKey[key] ?? key;
    return key;
  }

  Object? get(String key, Object? receiver) {
    final handlerTrap = trap('get');
    if (handlerTrap == null) return target.lookup(key);
    return interpreter.callFunction(handlerTrap, handler, [
      target,
      keyValue(key),
      receiver,
    ]);
  }

  void set(String key, Object? value, Object? receiver) {
    final handlerTrap = trap('set');
    if (handlerTrap == null) {
      interpreter.setProp(target, key, value);
      return;
    }
    final accepted = interpreter.callFunction(handlerTrap, handler, [
      target,
      keyValue(key),
      value,
      receiver,
    ]);
    if (!interpreter.toBoolean(accepted)) {
      interpreter.throwError(
        'TypeError',
        "'set' on proxy: trap returned falsish for property '$key'",
      );
    }
  }

  bool has(String key) {
    final handlerTrap = trap('has');
    if (handlerTrap == null) return target.has(key);
    return interpreter.toBoolean(
      interpreter.callFunction(handlerTrap, handler, [target, keyValue(key)]),
    );
  }

  bool delete(String key) {
    final handlerTrap = trap('deleteProperty');
    if (handlerTrap == null) return target.delete(key);
    return interpreter.toBoolean(
      interpreter.callFunction(handlerTrap, handler, [target, keyValue(key)]),
    );
  }

  bool hasOwn(String key) {
    final handlerTrap = trap('getOwnPropertyDescriptor');
    if (handlerTrap == null) return target.hasOwn(key);
    final descriptor = interpreter.callFunction(handlerTrap, handler, [
      target,
      keyValue(key),
    ]);
    return !isNullish(descriptor);
  }

  List<String> ownKeys() {
    final handlerTrap = trap('ownKeys');
    if (handlerTrap == null) return target.ownKeys();
    final result = interpreter.callFunction(handlerTrap, handler, [target]);
    final keys = <String>[];
    for (final item in interpreter.listFrom(result)) {
      if (item is JsSymbol) continue;
      keys.add(interpreter.toPropertyKey(item));
    }
    return keys;
  }

  void defineProperty(String key, Object? descriptor) {
    final handlerTrap = trap('defineProperty');
    if (handlerTrap == null) {
      final define = interpreter.getProp(
        interpreter.getProp(interpreter.globalObject, 'Object'),
        'defineProperty',
      );
      interpreter.callFunction(define, undefined, [target, key, descriptor]);
      return;
    }
    interpreter.callFunction(handlerTrap, handler, [
      target,
      keyValue(key),
      descriptor,
    ]);
  }
}

/// A proxy for an ordinary object.
final class JsProxy extends JsObject {
  JsProxy(this.core) : super(core.target.proto, Shape.exotic);

  final ProxyCore core;

  JsObject get target => core.target;

  @override
  String get className => target.className;

  @override
  Object? lookup(String key) => core.get(key, this);

  @override
  void put(String key, Object? value) => core.set(key, value, this);

  @override
  bool has(String key) => core.has(key);

  @override
  bool delete(String key) => core.delete(key);

  @override
  bool hasOwn(String key) => core.hasOwn(key);

  @override
  List<String> ownKeys() => core.ownKeys();

  @override
  Object? getOwn(String key) => switch (core.hasOwn(key)) {
    true => core.get(key, this),
    false => null,
  };
}

/// A proxy for a function, which stays callable.
final class JsProxyFunction extends NativeFunction {
  JsProxyFunction._(
    this.core,
    JsObject? proto,
    String name,
    NativeCall call,
    NativeConstruct? construct,
  ) : super(proto, name, call, construct: construct) {
    propShape = Shape.exotic;
  }

  factory JsProxyFunction(ProxyCore core) {
    final interpreter = core.interpreter;
    final target = core.target as JsFunction;
    Object? call(Object? thisValue, List<Object?> args) {
      final handlerTrap = core.trap('apply');
      if (handlerTrap == null) {
        return interpreter.callFunction(target, thisValue, args);
      }
      return interpreter.callFunction(handlerTrap, core.handler, [
        target,
        thisValue,
        interpreter.newArray(List<Object?>.of(args)),
      ]);
    }

    Object? construct(List<Object?> args, JsObject newTarget) {
      final handlerTrap = core.trap('construct');
      if (handlerTrap == null) {
        return interpreter.construct(target, args, switch (newTarget) {
          JsProxyFunction() => target,
          _ => newTarget,
        });
      }
      final result = interpreter.callFunction(handlerTrap, core.handler, [
        target,
        interpreter.newArray(List<Object?>.of(args)),
        newTarget,
      ]);
      if (result is! JsObject) {
        interpreter.throwError(
          'TypeError',
          'proxy [[Construct]] must return an object',
        );
      }
      return result;
    }

    return JsProxyFunction._(
      core,
      target.proto,
      target.name,
      call,
      switch (target.isConstructor) {
        true => construct,
        false => null,
      },
    );
  }

  final ProxyCore core;

  @override
  Object? lookup(String key) => core.get(key, this);

  @override
  void put(String key, Object? value) => core.set(key, value, this);

  @override
  bool has(String key) => core.has(key);

  @override
  bool delete(String key) => core.delete(key);

  @override
  bool hasOwn(String key) => core.hasOwn(key);

  @override
  List<String> ownKeys() => core.ownKeys();
}

extension ProxyBuiltins on Interpreter {
  /// The proxy's target, or the value itself when it is no proxy.
  Object? unwrapProxy(Object? value) => switch (value) {
    final JsProxy proxy => unwrapProxy(proxy.target),
    final JsProxyFunction proxy => unwrapProxy(proxy.core.target),
    _ => value,
  };

  void installProxy() {
    JsObject create(List<Object?> args) {
      final target = argAt(args, 0);
      final handler = argAt(args, 1);
      if (target is! JsObject || handler is! JsObject) {
        throwError(
          'TypeError',
          'Cannot create proxy with a non-object as target or handler',
        );
      }
      final core = ProxyCore(this, target, handler);
      return switch (target) {
        JsFunction() => JsProxyFunction(core),
        _ => JsProxy(core),
      };
    }

    final proxyConstructor = makeNative(
      'Proxy',
      (_, _) => throwError('TypeError', "Constructor Proxy requires 'new'"),
      arity: 2,
      construct: (args, _) => create(args),
    );
    globalObject.put('Proxy', proxyConstructor);
    method(proxyConstructor, 'revocable', (_, args) {
      final proxy = create(args);
      final result = newObject()..put('proxy', proxy);
      result.put(
        'revoke',
        makeNative('revoke', (_, _) {
          switch (proxy) {
            case final JsProxy value:
              value.core.handler = null;
            case final JsProxyFunction value:
              value.core.handler = null;
          }
          return undefined;
        }),
      );
      return result;
    }, arity: 2);

    // ───── Reflect ─────
    final reflect = newObject();
    globalObject.put('Reflect', reflect);
    reflect.put('@@toStringTag', 'Reflect');

    JsObject object(Object? value, String method) {
      if (value is JsObject) return value;
      throwError('TypeError', 'Reflect.$method called on non-object');
    }

    JsFunction objectMethod(String name) =>
        getProp(globalObject.lookup('Object'), name) as JsFunction;

    method(reflect, 'get', (_, args) {
      final target = object(argAt(args, 0), 'get');
      final key = toPropertyKey(argAt(args, 1));
      final receiver = switch (args.length > 2) {
        true => args[2],
        false => target,
      };
      final found = target.lookup(key);
      if (identical(found, missing)) return undefined;
      if (found is Accessor) {
        final getter = found.getter;
        if (getter == null) return undefined;
        return callFunction(getter, receiver, const []);
      }
      return found;
    }, arity: 2);
    method(reflect, 'set', (_, args) {
      final target = object(argAt(args, 0), 'set');
      final key = toPropertyKey(argAt(args, 1));
      final value = argAt(args, 2);
      final receiver = switch (args.length > 3) {
        true => args[3],
        false => target,
      };
      if (target.frozen) return false;
      // A setter on the target runs with the receiver as `this`.
      JsObject? cursor = target;
      while (cursor != null) {
        final raw = cursor.rawOwn(key);
        if (raw is Accessor) {
          final setter = raw.setter;
          if (setter == null) return false;
          callFunction(setter, receiver, [value]);
          return true;
        }
        if (raw != null || cursor.rawHas(key)) break;
        cursor = cursor.proto;
      }
      if (!target.extensible && !target.hasOwn(key)) return false;
      final destination = switch (receiver) {
        final JsProxy proxy when identical(proxy.target, target) => target,
        final JsObject other => other,
        _ => target,
      };
      destination.put(key, value);
      return true;
    }, arity: 3);
    method(reflect, 'has', (_, args) {
      return object(argAt(args, 0), 'has').has(toPropertyKey(argAt(args, 1)));
    }, arity: 2);
    method(reflect, 'deleteProperty', (_, args) {
      return object(
        argAt(args, 0),
        'deleteProperty',
      ).delete(toPropertyKey(argAt(args, 1)));
    }, arity: 2);
    method(reflect, 'ownKeys', (_, args) {
      final target = object(argAt(args, 0), 'ownKeys');
      final names = <Object?>[...target.ownKeys()];
      for (final key in target.rawKeys) {
        if (key.startsWith('\u0000')) continue;
        if (key.startsWith('@@')) {
          final symbol = symbolsByKey[key];
          if (symbol != null) names.add(symbol);
          continue;
        }
        if (!names.contains(key)) names.add(key);
      }
      if (target is JsArray && !names.contains('length')) names.add('length');
      return newArray(names);
    }, arity: 1);
    method(
      reflect,
      'getPrototypeOf',
      (_, args) => object(argAt(args, 0), 'getPrototypeOf').proto,
      arity: 1,
    );
    method(reflect, 'setPrototypeOf', (_, args) {
      final target = object(argAt(args, 0), 'setPrototypeOf');
      final proto = argAt(args, 1);
      if (!target.extensible) return false;
      target.proto = switch (proto) {
        final JsObject value => value,
        _ => null,
      };
      return true;
    }, arity: 2);
    method(reflect, 'defineProperty', (_, args) {
      final target = object(argAt(args, 0), 'defineProperty');
      try {
        callFunction(objectMethod('defineProperty'), undefined, [
          target,
          argAt(args, 1),
          argAt(args, 2),
        ]);
        return true;
      } on JsThrow {
        return false;
      }
    }, arity: 3);
    method(reflect, 'getOwnPropertyDescriptor', (_, args) {
      return callFunction(objectMethod('getOwnPropertyDescriptor'), undefined, [
        object(argAt(args, 0), 'getOwnPropertyDescriptor'),
        argAt(args, 1),
      ]);
    }, arity: 2);
    method(
      reflect,
      'isExtensible',
      (_, args) => object(argAt(args, 0), 'isExtensible').extensible,
      arity: 1,
    );
    method(reflect, 'preventExtensions', (_, args) {
      object(argAt(args, 0), 'preventExtensions').extensible = false;
      return true;
    }, arity: 1);
    method(reflect, 'apply', (_, args) {
      return callFunction(
        argAt(args, 0),
        argAt(args, 1),
        List<Object?>.of(listFrom(argAt(args, 2))),
      );
    }, arity: 3);
    method(reflect, 'construct', (_, args) {
      final newTarget = switch (args.length > 2) {
        true => args[2],
        false => argAt(args, 0),
      };
      return construct(
        argAt(args, 0),
        List<Object?>.of(listFrom(argAt(args, 1))),
        switch (newTarget) {
          final JsObject value => value,
          _ => null,
        },
      );
    }, arity: 2);
  }
}
