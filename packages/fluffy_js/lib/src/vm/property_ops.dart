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
    if (key is int && target is JsTypedArray) {
      if (key >= 0 && key < target.length) return target.get(key);
      return undefined;
    }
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

  /// Writes [key] on [target]. A write that cannot happen is ignored, or with
  /// [strict] throws the `TypeError` strict code gets.
  void setProp(
    Object? target,
    String key,
    Object? value, {
    bool strict = false,
    bool computed = false,
  }) {
    if (target is JsObject) {
      if (target.frozen) {
        if (strict) _refuseWrite(target, key);
        return;
      }
      final setter = _findSetter(target, key);
      if (identical(setter, _inheritedReadOnly)) {
        if (strict) _refuseWrite(target, key, inherited: true);
        return;
      }
      if (setter != null) {
        final function = setter.setter;
        if (function != null) {
          call1(function, target, value);
          return;
        }
        if (strict) {
          throwError(
            'TypeError',
            'Cannot set property $key of ${_objectLabel(target)} which has '
                'only a getter',
          );
        }
        return;
      }
      if (!target.extensible && !target.hasOwn(key)) {
        if (strict) _refuseWrite(target, key);
        return;
      }
      final readOnly = target.readOnly;
      if (readOnly != null && readOnly.contains(key)) {
        if (strict) _refuseWrite(target, key);
        return;
      }
      switch (computed) {
        case true:
          target.putComputed(key, value);
        case false:
          target.put(key, value);
      }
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
    if (strict) _refuseWriteOnPrimitive(target, key);
  }

  /// How an error message names [object]: `#<Foo>`, or `[object Array]`.
  String _objectLabel(JsObject object) {
    if (object is JsArray) return '[object Array]';
    final constructor = object.lookup('constructor');
    final name = switch (constructor) {
      final JsFunction function when function.name.isNotEmpty => function.name,
      _ => 'Object',
    };
    return '#<$name>';
  }

  Never _refuseWrite(JsObject target, String key, {bool inherited = false}) {
    if (inherited || target.hasOwn(key)) {
      throwError(
        'TypeError',
        "Cannot assign to read only property '$key' of object "
            "'${_objectLabel(target)}'",
      );
    }
    throwError(
      'TypeError',
      'Cannot add property $key, object is not extensible',
    );
  }

  Never _refuseWriteOnPrimitive(Object target, String key) {
    final kind = typeOf(target);
    final shown = switch (target) {
      JsSymbol() => target.toString(),
      _ => toStringValue(target),
    };
    final index = int.tryParse(key);
    final fixed =
        target is String &&
        (key == 'length' ||
            (index != null && index >= 0 && index < target.length));
    if (fixed) {
      throwError(
        'TypeError',
        "Cannot assign to read only property '$key' of string '$shown'",
      );
    }
    throwError(
      'TypeError',
      "Cannot create property '$key' on $kind '$shown'",
    );
  }

  /// Stands in for a setter when the property is a read-only one inherited
  /// from a prototype, which a write may not shadow.
  static final Accessor _inheritedReadOnly = Accessor();

  /// The setter a write to [key] would run, [_inheritedReadOnly] when a
  /// prototype holds it read-only, or null for an ordinary write.
  Accessor? _findSetter(JsObject target, String key) {
    // A function's `prototype` is its own writable property before anything
    // reads it, so a locked one further up the chain does not apply.
    final ownLazyPrototype =
        key == 'prototype' && target is JsFunction && target.hasLazyPrototype;
    if (ownLazyPrototype) return null;
    JsObject? cursor = target;
    while (cursor != null) {
      if (!cursor.hasNoRawProperties) {
        final found = cursor.rawOwn(key);
        if (found is Accessor && found is! RopeProperty) return found;
        if (found != null || cursor.rawHas(key)) {
          final readOnly = cursor.readOnly;
          final locked =
              !identical(cursor, target) &&
              readOnly != null &&
              readOnly.contains(key);
          return switch (locked) {
            true => _inheritedReadOnly,
            false => null,
          };
        }
      }
      cursor = cursor.proto;
    }
    return null;
  }

  void setElem(
    Object? target,
    Object? key,
    Object? value, {
    bool strict = false,
  }) {
    if (key is int && target is JsTypedArray) {
      if (key >= 0 && key < target.length) {
        target.store(key, switch (target.kind.isBig) {
          true => toBigIntStrict(value),
          false => toNumber(value),
        });
      }
      return;
    }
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
    setProp(
      target,
      toPropertyKey(key),
      value,
      strict: strict,
      computed: true,
    );
  }

  bool deleteProp(Object? target, String key) {
    if (target is JsObject) return target.delete(key);
    return true;
  }

  /// `delete` in strict code, where a property that cannot be removed is a
  /// `TypeError` instead of `false`.
  bool deletePropStrict(Object? target, String key) {
    final removed = deleteProp(target, key);
    if (removed || target is! JsObject) return removed;
    throwError(
      'TypeError',
      "Cannot delete property '$key' of ${_objectLabel(target)}",
    );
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
    final custom = constructor.rawGet('@@hasInstance');
    if (custom is JsFunction) {
      return toBoolean(call1(custom, constructor, value));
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
