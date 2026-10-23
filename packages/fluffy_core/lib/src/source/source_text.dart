/// A text buffer the arena's `(sourceStart, sourceLength)` spans point into.
/// The editor's rope adapts to this without the arena copying its text.
abstract interface class SourceText {
  int get length;

  int codeUnitAt(int index);

  /// The text in `[start, end)`.
  String slice(int start, int end);
}

/// A [SourceText] over a plain string.
final class StringSourceText implements SourceText {
  const StringSourceText(this.text);

  final String text;

  @override
  int get length => text.length;

  @override
  int codeUnitAt(int index) => text.codeUnitAt(index);

  @override
  String slice(int start, int end) => text.substring(start, end);
}
