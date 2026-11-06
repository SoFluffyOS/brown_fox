/// How Arabic letters join their neighbours (Unicode's Joining_Type), for
/// the letters on either side of the edge between two texts: the text
/// engine shapes each font's run alone, so a letter at the edge of a run
/// takes the form of a letter standing alone unless a zero-width joiner
/// stands beside it in the same run.
abstract final class ArabicJoining {
  static const int zeroWidthJoiner = 0x200D;

  /// Whether the last letter of [text] joins the letter after it: dual
  /// joining or join causing, past the marks over it.
  static bool joinsNext(String text) {
    for (var index = text.length - 1; index >= 0; index--) {
      final unit = text.codeUnitAt(index);
      if (_isMark(unit)) continue;
      return _isDual(unit) || unit == _tatweel;
    }
    return false;
  }

  /// Whether the first letter of [text] joins the letter before it: dual
  /// or right joining, or join causing.
  static bool joinsPrevious(String text) {
    if (text.isEmpty) return false;
    final unit = text.codeUnitAt(0);
    return _isDual(unit) || _isRight(unit) || unit == _tatweel;
  }

  static const int _tatweel = 0x0640;

  static bool _isMark(int unit) =>
      (unit >= 0x064B && unit <= 0x065F) ||
      unit == 0x0670 ||
      (unit >= 0x06D6 && unit <= 0x06ED && unit != 0x06DD && unit != 0x06DE);

  static bool _isDual(int unit) =>
      unit == 0x0626 ||
      unit == 0x0628 ||
      (unit >= 0x062A && unit <= 0x062E) ||
      (unit >= 0x0633 && unit <= 0x063F) ||
      (unit >= 0x0641 && unit <= 0x0647) ||
      unit == 0x0649 ||
      unit == 0x064A ||
      unit == 0x066E ||
      unit == 0x066F ||
      (unit >= 0x0678 && unit <= 0x0687) ||
      (unit >= 0x069A && unit <= 0x06BF) ||
      unit == 0x06C1 ||
      unit == 0x06C2 ||
      unit == 0x06CC ||
      unit == 0x06CE ||
      (unit >= 0x06D0 && unit <= 0x06D1);

  static bool _isRight(int unit) =>
      (unit >= 0x0622 && unit <= 0x0625) ||
      unit == 0x0627 ||
      unit == 0x0629 ||
      (unit >= 0x062F && unit <= 0x0632) ||
      unit == 0x0648 ||
      (unit >= 0x0671 && unit <= 0x0677) ||
      (unit >= 0x0688 && unit <= 0x0699) ||
      unit == 0x06C0 ||
      (unit >= 0x06C3 && unit <= 0x06CB) ||
      unit == 0x06CD ||
      unit == 0x06CF ||
      unit == 0x06D2 ||
      unit == 0x06D3;
}
