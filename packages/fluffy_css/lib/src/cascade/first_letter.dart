/// The first letter of a block's text as `::first-letter` takes it: the
/// first typographic letter unit after white space, with the punctuation
/// before it and the punctuation after it up to a space.
abstract final class FirstLetter {
  /// The letter of [text] and the end of it in [text], or `null` when it
  /// holds no letter.
  static ({String letters, int end})? of(String text) {
    final length = text.length;
    var index = 0;
    while (index < length && _isSpace(text.codeUnitAt(index))) {
      index++;
    }
    final start = index;
    while (index < length && isPunctuation(_codeAt(text, index))) {
      index += _width(text, index);
    }
    if (index >= length) return null;
    final letter = _codeAt(text, index);
    if (_isSpace(letter)) return null;
    index += _width(text, index);
    // Marks that combine with the letter belong to it.
    while (index < length && _isMark(text.codeUnitAt(index))) {
      index++;
    }
    while (index < length && isPunctuation(_codeAt(text, index))) {
      index += _width(text, index);
    }
    return (letters: text.substring(start, index), end: index);
  }

  static bool _isSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0C ||
      unit == 0x0D;

  static bool _isMark(int unit) =>
      (unit >= 0x0300 && unit <= 0x036F) ||
      (unit >= 0x1AB0 && unit <= 0x1AFF) ||
      (unit >= 0x1DC0 && unit <= 0x1DFF) ||
      (unit >= 0x20D0 && unit <= 0x20FF) ||
      (unit >= 0xFE20 && unit <= 0xFE2F);

  static int _codeAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    final high = unit >= 0xD800 && unit <= 0xDBFF && index + 1 < text.length;
    if (!high) return unit;
    final low = text.codeUnitAt(index + 1);
    return 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
  }

  static int _width(String text, int index) => switch (_codeAt(
        text,
        index,
      ) >=
      0x10000) {
    true => 2,
    false => 1,
  };

  /// Whether [code] is punctuation that opens, closes, quotes or stands
  /// alone (general categories Ps, Pe, Pi, Pf and Po), which the first
  /// letter takes with it.
  static bool isPunctuation(int code) {
    if (code < 0x80) {
      return switch (code) {
        0x21 || 0x22 || 0x23 || 0x25 || 0x26 || 0x27 || 0x28 || 0x29 => true,
        0x2A || 0x2C || 0x2E || 0x2F || 0x3A || 0x3B || 0x3F || 0x40 => true,
        0x5B || 0x5C || 0x5D || 0x7B || 0x7D => true,
        _ => false,
      };
    }
    return switch (code) {
      0xA1 || 0xA7 || 0xAB || 0xB6 || 0xB7 || 0xBB || 0xBF => true,
      >= 0x2018 && <= 0x2027 => true,
      >= 0x2030 && <= 0x203E => true,
      >= 0x2041 && <= 0x2043 => true,
      >= 0x2045 && <= 0x2051 => true,
      0x2053 => true,
      >= 0x2055 && <= 0x205E => true,
      >= 0x3001 && <= 0x3003 => true,
      >= 0x3008 && <= 0x3011 => true,
      >= 0x3014 && <= 0x301F => true,
      >= 0xFF01 && <= 0xFF03 => true,
      >= 0xFF05 && <= 0xFF0A => true,
      0xFF0C || 0xFF0E || 0xFF0F || 0xFF1A || 0xFF1B || 0xFF1F => true,
      0xFF20 || 0xFF3B || 0xFF3C || 0xFF3D || 0xFF5B || 0xFF5D => true,
      >= 0xFF5F && <= 0xFF65 => true,
      _ => false,
    };
  }
}
