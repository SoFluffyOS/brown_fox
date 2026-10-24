part of 'interpreter.dart';

extension PropertyOps on Interpreter {
  /// Reads property [key] of [target], following prototypes and getters.
  Object? getProp(Object? target, String key) {
    if (target is JsObject) {
      final value = target.lookup(key);
      if (identical(value, missing)) return undefined;
      if (value is Accessor) {
        final getter = value.getter;
        if (getter == null) return undefined;
        return callFunction(getter, target, const []);
      }
      return value;
    }
    if (target is String) return _stringProperty(target, key);
    if (target is num) return _primitiveProperty(numberProto, target, key);
    if (target is bool) return _primitiveProperty(booleanProto, target, key);
    if (target is JsSymbol) return _primitiveProperty(symbolProto, target, key);
    if (target is BigInt) return _primitiveProperty(bigintProto, target, key);
    final name = switch (target) {
      null => 'null',
      _ => 'undefined',
    };
    throwError('TypeError', "Cannot read properties of $name (reading '$key')");
  }

  Object? _stringProperty(String text, String key) {
    if (key == 'length') return text.length;
    final first = key.isEmpty ? 0 : key.codeUnitAt(0);
    if (first >= 0x30 && first <= 0x39) {
      final index = int.tryParse(key);
      if (index != null) {
        if (index >= 0 && index < text.length) return text[index];
        return undefined;
      }
    }
    return _primitiveProperty(stringProto, text, key);
  }

  Object? _primitiveProperty(JsObject proto, Object primitive, String key) {
    final value = proto.lookup(key);
    if (identical(value, missing)) return undefined;
    if (value is Accessor) {
      final getter = value.getter;
      if (getter == null) return undefined;
      return callFunction(getter, primitive, const []);
    }
    return value;
  }

  /// `target[key]` for any key value.
  Object? getElem(Object? target, Object? key) {
    if (key is int && target is JsArray) {
      final list = target.list;
      if (key >= 0 && key < list.length) {
        final item = list[key];
        if (identical(item, hole)) return undefined;
        return item;
      }
      return undefined;
    }
    if (key is int && target is String) {
      if (key >= 0 && key < target.length) return target[key];
      return undefined;
    }
    return getProp(target, toPropertyKey(key));
  }

  void setProp(Object? target, String key, Object? value) {
    if (target is JsObject) {
      if (target.frozen) return;
      final setter = _findSetter(target, key);
      if (setter != null) {
        final function = setter.setter;
        if (function != null) callFunction(function, target, [value]);
        return;
      }
      if (!target.extensible && !target.hasOwn(key)) return;
      final readOnly = target.readOnly;
      if (readOnly != null && readOnly.contains(key)) return;
      target.put(key, value);
      return;
    }
    if (target == null || identical(target, undefined)) {
      final name = switch (target) {
        null => 'null',
        _ => 'undefined',
      };
      throwError(
        'TypeError',
        "Cannot set properties of $name (setting '$key')",
      );
    }
  }

  Accessor? _findSetter(JsObject target, String key) {
    JsObject? cursor = target;
    while (cursor != null) {
      final map = cursor.props;
      if (map != null) {
        final found = switch (cursor) {
          JsGlobalObject() => cursor.rawOwn(key),
          _ => map[key],
        };
        if (found is Accessor && found is! RopeProperty) return found;
        if (found != null || map.containsKey(key)) return null;
      }
      cursor = cursor.proto;
    }
    return null;
  }

  void setElem(Object? target, Object? key, Object? value) {
    if (key is int && target is JsArray && !target.frozen) {
      final list = target.list;
      if (key >= 0 && key < list.length) {
        list[key] = value;
        return;
      }
      if (key == list.length) {
        list.add(value);
        return;
      }
    }
    setProp(target, toPropertyKey(key), value);
  }

  bool deleteProp(Object? target, String key) {
    if (target is JsObject) return target.delete(key);
    return true;
  }

  bool hasProperty(Object? target, String key) {
    if (target is! JsObject) {
      throwError(
        'TypeError',
        "Cannot use 'in' operator to search for '$key' in a primitive",
      );
    }
    return target.has(key);
  }

  bool instanceOf(Object? value, Object? constructor) {
    if (constructor is! JsFunction) {
      throwError(
        'TypeError',
        "Right-hand side of 'instanceof' is not callable",
      );
    }
    final custom = constructor.props?['@@hasInstance'];
    if (custom is JsFunction) {
      return toBoolean(callFunction(custom, constructor, [value]));
    }
    if (value is! JsObject) return false;
    final target = constructor is BoundFunction
        ? constructor.target
        : constructor;
    final prototype = getProp(target, 'prototype');
    if (prototype is! JsObject) return false;
    JsObject? cursor = value.proto;
    while (cursor != null) {
      if (identical(cursor, prototype)) return true;
      cursor = cursor.proto;
    }
    return false;
  }
}
