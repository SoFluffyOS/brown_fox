part of 'interpreter.dart';

extension RopeOps on Interpreter {
  /// `left + right` for `target += right`, where [left] was read from the
  /// target before `right` ran and [length] is its length then (`-1` unless
  /// it was a [JsRope]). Strings that grow past [JsRope.minLength] become a
  /// rope the target keeps; the result is a rope or an ordinary value.
  Object? ropeAppend(Object? left, int length, Object? right) {
    if (length == _noRope) return add(left, right);
    switch (left) {
      case final JsRope rope:
        final piece = _appendedText(right);
        chargeString(rope.length + piece.length, piece.length);
        // Evaluating `right` appended to the same target: JavaScript added to
        // the older value, so those appends are dropped.
        if (rope.length != length) return rope.prefix(length) + piece;
        rope.append(piece);
        return rope;
      case final String text:
        final piece = _appendedText(right);
        if (text.length + piece.length < JsRope.minLength) return text + piece;
        chargeString(text.length + piece.length, piece.length);
        return JsRope(text, piece);
      default:
        return add(left, right);
    }
  }

  /// What `'' + value` yields: the text appended to a string.
  String _appendedText(Object? value) {
    if (value is String) return value;
    return toStringValue(toPrimitive(value, 'default'));
  }

  /// The plain value of [raw], which a variable or global may hold as a rope.
  Object? flat(Object? raw) => switch (raw) {
    final JsRope rope => rope.flatten(),
    _ => raw,
  };
}

/// The length that tells [Interpreter.ropeAppend] the target cannot keep a
/// rope, so the append is an ordinary add.
const int _noRope = -2;

extension PropertyRopes on Interpreter {
  /// [target] when it stores its properties in a plain map no subclass
  /// intercepts, so a rope property ([Accessor.rope]) can sit in it.
  JsObject? _ropeHolder(Object? target) => switch (target) {
    JsObject(frozen: false) when identical(target.runtimeType, JsObject) =>
      target,
    _ => null,
  };

  /// The load half of `object.name += ...` and `object[key] += ...`: replaces
  /// the operands on top of the stack with the held value and its rope length
  /// (see [SpecialLoad]). Returns the new stack height.
  int _loadHeldForAppend(
    Fiber fiber,
    int kind,
    List<Object?> constants,
    int operand,
  ) {
    final sp = fiber.sp;
    switch (kind) {
      case SpecialLoad.ropeLength:
        final length = _ropeLength(fiber.stack[sp - 1]);
        fiber.stack[sp] = length;
        return sp + 1;
      case SpecialLoad.ropeProp:
        final target = fiber.stack[sp - 1];
        _pushHeld(fiber, sp - 1, target, constants[operand] as String);
        return sp + 1;
      default:
        final target = fiber.stack[sp - 2];
        final key = fiber.stack[sp - 1];
        if (_ropeHolder(target) != null) {
          _pushHeld(fiber, sp - 2, target, toPropertyKey(key));
          return sp;
        }
        final held = getElem(target, key);
        fiber.stack[sp - 2] = held;
        fiber.stack[sp - 1] = _noRope;
        return sp;
    }
  }

  /// Writes the held value of `target[key]` at [slot] and its length after it.
  void _pushHeld(Fiber fiber, int slot, Object? target, String key) {
    if (_ropeHolder(target) case final holder?) {
      switch (holder.rawGet(key)) {
        case Accessor(rope: final rope?):
          fiber.stack[slot] = rope;
          fiber.stack[slot + 1] = rope.length;
          return;
        case final String text:
          fiber.stack[slot] = text;
          fiber.stack[slot + 1] = -1;
          return;
      }
    }
    final held = getProp(target, key);
    fiber.stack[slot] = held;
    fiber.stack[slot + 1] = _noRope;
  }

  /// The store half: pops the operands and the appended value and writes it
  /// to the property, keeping a rope there when the object can hold one.
  /// Returns the new stack height.
  int _storeAppended(
    Fiber fiber,
    int kind,
    List<Object?> constants,
    int operand,
  ) {
    final sp = fiber.sp;
    switch (kind) {
      case SpecialStore.prop:
        final target = fiber.stack[sp - 2];
        final joined = fiber.stack[sp - 1];
        _storeJoined(target, constants[operand] as String, joined);
        return sp - 2;
      default:
        final target = fiber.stack[sp - 3];
        final key = fiber.stack[sp - 2];
        final joined = fiber.stack[sp - 1];
        if (_ropeHolder(target) != null) {
          _storeJoined(target, toPropertyKey(key), joined);
          return sp - 3;
        }
        setElem(target, key, flat(joined));
        return sp - 3;
    }
  }

  void _storeJoined(Object? target, String key, Object? joined) {
    final holder = _ropeHolder(target);
    if (joined is JsRope && holder != null) {
      switch (holder.rawGet(key)) {
        case Accessor(rope: final rope?) when identical(rope, joined):
          return;
        case Accessor(rope: _?) || String():
          holder.put(key, _ropeProperty(joined));
          return;
      }
    }
    setProp(target, key, flat(joined));
  }

  Accessor _ropeProperty(JsRope rope) => Accessor.rope(
    rope,
    makeNative('get', (_, _) => rope.flatten()),
  );
}
