/// A text field's state as an input method sees it: the text, the selection
/// as the end that stays and the end that moves, and the range still being
/// composed (`-1` for none).
final class EditingValue {
  const EditingValue(
    this.text,
    this.selectionBase,
    this.selectionExtent, {
    this.composingStart = -1,
    this.composingEnd = -1,
  });

  final String text;
  final int selectionBase;
  final int selectionExtent;
  final int composingStart;
  final int composingEnd;

  @override
  bool operator ==(Object other) =>
      other is EditingValue &&
      other.text == text &&
      other.selectionBase == selectionBase &&
      other.selectionExtent == selectionExtent &&
      other.composingStart == composingStart &&
      other.composingEnd == composingEnd;

  @override
  int get hashCode => Object.hash(
    text,
    selectionBase,
    selectionExtent,
    composingStart,
    composingEnd,
  );

  @override
  String toString() =>
      'EditingValue($text, $selectionBase..$selectionExtent, '
      'composing $composingStart..$composingEnd)';
}
