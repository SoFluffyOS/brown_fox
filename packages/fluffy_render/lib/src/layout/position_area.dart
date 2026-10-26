/// The regions of a `position-area`: columns and rows of the three around
/// the anchor, 0 before it, 1 across it, 2 after it.
final class PositionArea {
  const PositionArea(
    this.columnStart,
    this.columnEnd,
    this.rowStart,
    this.rowEnd,
  );

  final int columnStart;
  final int columnEnd;
  final int rowStart;
  final int rowEnd;

  /// The area mirrored across the anchor in the block axis, the inline
  /// axis, or both.
  PositionArea flipped({required bool block, required bool inline}) {
    final (columnFrom, columnTo) = switch (inline) {
      true => (2 - columnEnd, 2 - columnStart),
      false => (columnStart, columnEnd),
    };
    final (rowFrom, rowTo) = switch (block) {
      true => (2 - rowEnd, 2 - rowStart),
      false => (rowStart, rowEnd),
    };
    return PositionArea(columnFrom, columnTo, rowFrom, rowTo);
  }

  /// The area with its rows and columns swapped, as `flip-start` does.
  PositionArea get transposed =>
      PositionArea(rowStart, rowEnd, columnStart, columnEnd);

  static (int, int)? _column(String word) => switch (word) {
    'left' || 'x-start' || 'inline-start' || 'self-x-start' => (0, 0),
    'right' || 'x-end' || 'inline-end' || 'self-x-end' => (2, 2),
    'span-left' || 'span-x-start' || 'span-inline-start' => (0, 1),
    'span-right' || 'span-x-end' || 'span-inline-end' => (1, 2),
    _ => null,
  };

  static (int, int)? _row(String word) => switch (word) {
    'top' || 'y-start' || 'block-start' || 'self-y-start' => (0, 0),
    'bottom' || 'y-end' || 'block-end' || 'self-y-end' => (2, 2),
    'span-top' || 'span-y-start' || 'span-block-start' => (0, 1),
    'span-bottom' || 'span-y-end' || 'span-block-end' => (1, 2),
    _ => null,
  };

  /// Keywords that fit either axis.
  static (int, int)? _either(String word) => switch (word) {
    'center' => (1, 1),
    'span-all' => (0, 2),
    'start' || 'self-start' => (0, 0),
    'end' || 'self-end' => (2, 2),
    'span-start' || 'span-self-start' => (0, 1),
    'span-end' || 'span-self-end' => (1, 2),
    _ => null,
  };

  static PositionArea? parse(String text) {
    final words = text.trim().toLowerCase().split(RegExp(r'\s+'));
    if (words.isEmpty || words.length > 2) return null;
    (int, int)? column;
    (int, int)? row;
    final pending = <(int, int)>[];
    for (final word in words) {
      if (_column(word) case final found?) {
        if (column != null) return null;
        column = found;
        continue;
      }
      if (_row(word) case final found?) {
        if (row != null) return null;
        row = found;
        continue;
      }
      final either = _either(word);
      if (either == null) return null;
      pending.add(either);
    }
    // Keywords that fit either axis fill the rows first, as the block axis
    // comes first, then the columns; one alone covers both.
    if (words.length == 1 && pending.length == 1) {
      return PositionArea(
        pending.first.$1,
        pending.first.$2,
        pending.first.$1,
        pending.first.$2,
      );
    }
    for (final either in pending) {
      if (row == null) {
        row = either;
        continue;
      }
      column ??= either;
    }
    final (columnStart, columnEnd) = column ?? (0, 2);
    final (rowStart, rowEnd) = row ?? (0, 2);
    return PositionArea(columnStart, columnEnd, rowStart, rowEnd);
  }
}
