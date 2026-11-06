import 'dart:math' as math;

/// Where two texts differ: the part they start with and the part they end
/// with stay, what is between changed.
final class TextDiff {
  const TextDiff._(this.prefix, this.oldEnd, this.newEnd);

  factory TextDiff.of(String before, String after) {
    final shortest = math.min(before.length, after.length);
    var prefix = 0;
    while (prefix < shortest &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shortest - prefix &&
        before.codeUnitAt(before.length - 1 - suffix) ==
            after.codeUnitAt(after.length - 1 - suffix)) {
      suffix++;
    }
    return TextDiff._(prefix, before.length - suffix, after.length - suffix);
  }

  /// How far the texts read the same from the start.
  final int prefix;

  /// Where the changed part ends in the text before.
  final int oldEnd;

  /// Where the changed part ends in the text after.
  final int newEnd;

  /// Where [offset] of the text before is in the text after: past the
  /// change it moves with the text, inside it it goes to its end.
  int map(int offset) {
    if (offset <= prefix) return offset;
    if (offset >= oldEnd) return offset - oldEnd + newEnd;
    return newEnd;
  }
}
