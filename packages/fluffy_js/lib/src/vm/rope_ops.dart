part of 'interpreter.dart';

extension RopeOps on Interpreter {
  /// `left + right` for `target += right`, where [left] was read from the
  /// target before `right` ran and [length] is its length then (`-1` unless
  /// it was a [JsRope]). Strings that grow past [JsRope.minLength] become a
  /// rope the target keeps; the result is a rope or an ordinary value.
  Object? ropeAppend(Object? left, int length, Object? right) {
    switch (left) {
      case final JsRope rope:
        final piece = _appendedText(right);
        // Evaluating `right` appended to the same target: JavaScript added to
        // the older value, so those appends are dropped.
        if (rope.length != length) return rope.prefix(length) + piece;
        rope.append(piece);
        return rope;
      case final String text:
        final piece = _appendedText(right);
        if (text.length + piece.length < JsRope.minLength) return text + piece;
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

  /// Stores [value], possibly a rope, into global [name]. A rope only goes in
  /// when the property is an own plain string, so setters, frozen objects and
  /// non-extensible globals keep their rules.
  void storeGlobalRope(String name, Object? value) {
    if (value is JsRope) {
      final existing = globalObject.props?[name];
      final plainText = existing is String || existing is JsRope;
      if (plainText && !globalObject.frozen) {
        globalObject.put(name, value);
        return;
      }
    }
    setProp(globalObject, name, flat(value));
  }
}
