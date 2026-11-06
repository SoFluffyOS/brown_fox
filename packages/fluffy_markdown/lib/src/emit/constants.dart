/// Text the Markdown tree needs that its source does not hold, kept in one
/// buffer of the arena so attribute values and text nodes can point into
/// it instead of copying.
abstract final class MarkdownConstants {
  static const String text = '\n   ↩leftcenterrightcheckbox\u200b';

  static const int newline = 0;
  static const int spaces = 1;
  static const int backref = 4;
  static const int left = 5;
  static const int center = 9;
  static const int right = 15;
  static const int checkbox = 20;

  /// The zero-width space that gives an empty line after a line break at
  /// the end of a paragraph its height, built for editing.
  static const int zeroWidthSpace = 28;
  static const int empty = 29;

  /// The `(start, length)` of each alignment's name, by `l`, `c` or `r`.
  static (int, int) alignment(int mark) => switch (mark) {
    0x6C => (left, 4),
    0x63 => (center, 6),
    _ => (right, 5),
  };
}
