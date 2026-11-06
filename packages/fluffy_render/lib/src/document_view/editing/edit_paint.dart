import 'dart:ui' as ui;

/// What an editable document view draws over its page: the selection or
/// the caret, and the text an input method is composing, in offsets of the
/// text the page was built from.
final class EditPaint {
  const EditPaint({
    required this.text,
    required this.base,
    required this.extent,
    required this.caretColor,
    required this.selectionColor,
    this.showsCaret = true,
    this.composing,
  });

  /// The text the offsets are offsets of: the page draws them only once it
  /// is built from it.
  final String text;

  final int base;
  final int extent;
  final ui.Color caretColor;
  final ui.Color selectionColor;

  /// Whether the caret is drawn, which it is not while it blinks off.
  final bool showsCaret;

  /// The text an input method is composing, underlined.
  final (int, int)? composing;

  bool get collapsed => base == extent;

  @override
  bool operator ==(Object other) =>
      other is EditPaint &&
      identical(other.text, text) &&
      other.base == base &&
      other.extent == extent &&
      other.caretColor == caretColor &&
      other.selectionColor == selectionColor &&
      other.showsCaret == showsCaret &&
      other.composing == composing;

  @override
  int get hashCode => Object.hash(
    identityHashCode(text),
    base,
    extent,
    caretColor,
    selectionColor,
    showsCaret,
    composing,
  );
}
