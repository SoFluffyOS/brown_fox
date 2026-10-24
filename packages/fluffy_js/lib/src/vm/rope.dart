import 'package:fluffy_js/src/vm/values.dart';

/// A string being built by repeated `+=`. Only the variable or global
/// property being appended to ever holds one; every read that is not another
/// append turns it into a plain [String] first, so scripts never see it.
///
/// Appends go to a buffer and the buffer is joined to the head on demand,
/// which makes a loop of appends linear instead of copying the whole string
/// each time.
final class JsRope {
  JsRope(String head, String tail) : _head = head, length = head.length {
    append(tail);
  }

  /// Results shorter than this are concatenated directly; a buffer costs more
  /// than it saves for small strings.
  static const int minLength = 256;

  String _head;
  StringBuffer? _tail;

  /// Length in UTF-16 code units.
  int length;

  void append(String piece) {
    if (piece.isEmpty) return;
    (_tail ??= StringBuffer()).write(piece);
    length += piece.length;
  }

  /// The whole text. Joins pending appends once and keeps only the result.
  String flatten() {
    final tail = _tail;
    if (tail == null) return _head;
    _tail = null;
    return _head = _head + tail.toString();
  }

  /// The first [count] units, for a read that started before later appends.
  String prefix(int count) => flatten().substring(0, count);
}

/// A [JsRope] stored as the value of an own property of a plain object, for
/// `object.name += text` loops.
///
/// It is an [Accessor] so every reader that already honours getters sees the
/// flattened text through [getter], and the property read path stays free of
/// rope checks. Only the append opcodes look inside; writes and
/// redefinitions replace it.
final class RopeProperty extends Accessor {
  RopeProperty(this.rope, NativeFunction getter) : super(getter: getter);

  final JsRope rope;
}
