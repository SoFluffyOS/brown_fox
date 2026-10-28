/// Which way a letter reads, the part of bidirectional text a box's edges
/// depend on.
abstract final class ReadingDirection {
  /// 1 for a letter that reads from the right, -1 for one that reads from
  /// the left, 0 for anything else.
  static int of(int unit) {
    final fromRight =
        (unit >= 0x0590 && unit <= 0x08FF) ||
        (unit >= 0xFB1D && unit <= 0xFDFF) ||
        (unit >= 0xFE70 && unit <= 0xFEFF) ||
        unit == 0x200F;
    if (fromRight) return 1;
    final fromLeft =
        (unit >= 0x41 && unit <= 0x5A) ||
        (unit >= 0x61 && unit <= 0x7A) ||
        (unit >= 0xC0 && unit < 0x0590 && unit != 0xD7 && unit != 0xF7);
    return switch (fromLeft) {
      true => -1,
      false => 0,
    };
  }

  /// How the last letter of [text] reads, 0 when it has none.
  static int ofLast(String text) {
    for (var index = text.length - 1; index >= 0; index--) {
      final reading = of(text.codeUnitAt(index));
      if (reading != 0) return reading;
    }
    return 0;
  }
}
