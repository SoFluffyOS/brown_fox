/// The selected part of a text control's value. The caret sits at [end],
/// or at [start] when [backward]; an empty selection is just the caret.
final class TextControlSelection {
  const TextControlSelection(this.start, this.end, {this.backward = false});

  final int start;
  final int end;
  final bool backward;

  /// Where the caret is: the end a shift-arrow moves.
  int get extent => switch (backward) {
    true => start,
    false => end,
  };

  /// The end that stays put while the selection grows.
  int get base => switch (backward) {
    true => end,
    false => start,
  };

  bool get isCollapsed => start == end;

  @override
  bool operator ==(Object other) =>
      other is TextControlSelection &&
      other.start == start &&
      other.end == end &&
      other.backward == backward;

  @override
  int get hashCode => Object.hash(start, end, backward);
}
