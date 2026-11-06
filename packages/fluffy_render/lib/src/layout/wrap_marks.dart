/// The places a line may wrap without a space, after a hyphen or between
/// two Chinese or Japanese characters, marked with a zero-width space so a
/// line beside a float can be ended there (see `FloatLines`): the text
/// engine ends a line only at a character it can write as a break, and
/// such places have none.
///
/// Only the plainest places are marked, where every line breaking rule
/// allows a break: after a hyphen between two letters, between ideographs
/// and kana, and after the punctuation that closes a clause. A place in
/// doubt is left unmarked, so a mark never lets a line wrap where it could
/// not.
abstract final class WrapMarks {
  static const int zeroWidth = 0x200B;

  /// [text] with a zero-width space at each place it may wrap without a
  /// space, or [text] itself when it has none.
  static String marked(String text) {
    var first = -1;
    for (var index = 0; index + 1 < text.length; index++) {
      if (follows(text, index)) {
        first = index;
        break;
      }
    }
    if (first < 0) return text;
    final out = StringBuffer(text.substring(0, first));
    for (var index = first; index < text.length; index++) {
      out.writeCharCode(text.codeUnitAt(index));
      if (follows(text, index)) out.writeCharCode(zeroWidth);
    }
    return out.toString();
  }

  /// Whether a mark follows the character at [index] of [text].
  static bool follows(String text, int index) {
    if (index + 1 >= text.length) return false;
    final unit = text.codeUnitAt(index);
    final next = text.codeUnitAt(index + 1);
    if (unit == _hyphen) {
      return index > 0 &&
          _isLetter(text.codeUnitAt(index - 1)) &&
          _isLetter(next);
    }
    return unit >= 0x3001 &&
        next >= 0x3008 &&
        (_isIdeograph(unit) || _isSmallKana(unit) || _closes(unit)) &&
        (_isIdeograph(next) || _opens(next));
  }

  /// Whether a line may wrap before [unit] after an atomic inline box: a
  /// letter, a digit or an ideograph, which no line breaking rule keeps
  /// with the box before it.
  static bool startsWord(int unit) =>
      _isLetter(unit) || (unit >= 0x30 && unit <= 0x39) || _isIdeograph(unit);

  static const int _hyphen = 0x2D;

  static bool _isLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0xC0 && unit <= 0x24F && unit != 0xD7 && unit != 0xF7);

  static bool _isIdeograph(int unit) =>
      (unit >= 0x4E00 && unit <= 0x9FFF) ||
      (unit >= 0x3400 && unit <= 0x4DBF) ||
      (unit >= 0xF900 && unit <= 0xFAFF) ||
      (unit >= 0x3041 && unit <= 0x3096 && !_isSmallKana(unit)) ||
      (unit >= 0x30A1 && unit <= 0x30FA && !_isSmallKana(unit));

  /// Small kana and the prolonged sound mark, which may end a line but
  /// start one only under some rules.
  static bool _isSmallKana(int unit) => switch (unit) {
    0x3041 || 0x3043 || 0x3045 || 0x3047 || 0x3049 || 0x3063 => true,
    0x3083 || 0x3085 || 0x3087 || 0x308E || 0x3095 || 0x3096 => true,
    0x30A1 || 0x30A3 || 0x30A5 || 0x30A7 || 0x30A9 || 0x30C3 => true,
    0x30E3 || 0x30E5 || 0x30E7 || 0x30EE || 0x30F5 || 0x30F6 => true,
    0x30FC => true,
    _ => false,
  };

  /// Punctuation that closes a clause or a bracket, after which a line may
  /// wrap.
  static bool _closes(int unit) => switch (unit) {
    0x3001 || 0x3002 || 0xFF0C || 0xFF0E || 0xFF01 || 0xFF1F => true,
    0x300D || 0x300F || 0xFF09 || 0x3011 || 0x3009 || 0x300B => true,
    _ => false,
  };

  /// Opening brackets, before which a line may wrap.
  static bool _opens(int unit) => switch (unit) {
    0x300C || 0x300E || 0xFF08 || 0x3010 || 0x3008 || 0x300A => true,
    _ => false,
  };
}
