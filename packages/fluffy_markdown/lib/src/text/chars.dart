import 'package:fluffy_markdown/src/text/text.dart';

/// Character classes of the Markdown grammar, over UTF-16 code units and
/// code points.
abstract final class Chars {
  static const int tab = 0x09;
  static const int lineFeed = 0x0A;
  static const int carriageReturn = 0x0D;
  static const int space = 0x20;
  static const int bang = 0x21;
  static const int quote = 0x22;
  static const int hash = 0x23;
  static const int percent = 0x25;
  static const int ampersand = 0x26;
  static const int apostrophe = 0x27;
  static const int openParen = 0x28;
  static const int closeParen = 0x29;
  static const int star = 0x2A;
  static const int plus = 0x2B;
  static const int dash = 0x2D;
  static const int dot = 0x2E;
  static const int slash = 0x2F;
  static const int colon = 0x3A;
  static const int lessThan = 0x3C;
  static const int equals = 0x3D;
  static const int greaterThan = 0x3E;
  static const int question = 0x3F;
  static const int at = 0x40;
  static const int openBracket = 0x5B;
  static const int backslash = 0x5C;
  static const int closeBracket = 0x5D;
  static const int caret = 0x5E;
  static const int underscore = 0x5F;
  static const int backtick = 0x60;
  static const int pipe = 0x7C;
  static const int tilde = 0x7E;

  static bool isSpaceOrTab(int unit) => unit == space || unit == tab;

  static bool isLineEnd(int unit) => unit == lineFeed || unit == carriageReturn;

  /// Space, tab, line feed, line tabulation, form feed or carriage return.
  static bool isAsciiSpace(int unit) =>
      unit == space || (unit >= tab && unit <= carriageReturn);

  static bool isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static bool isAsciiLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);

  static bool isAsciiAlphanumeric(int unit) =>
      isAsciiLetter(unit) || isDigit(unit);

  static bool isHexDigit(int unit) =>
      isDigit(unit) ||
      (unit >= 0x41 && unit <= 0x46) ||
      (unit >= 0x61 && unit <= 0x66);

  /// ASCII punctuation, which a backslash escapes.
  static bool isAsciiPunctuation(int unit) =>
      (unit >= 0x21 && unit <= 0x2F) ||
      (unit >= 0x3A && unit <= 0x40) ||
      (unit >= 0x5B && unit <= 0x60) ||
      (unit >= 0x7B && unit <= 0x7E);

  /// Unicode whitespace: the Zs category, tab, line feed, form feed and
  /// carriage return.
  static bool isUnicodeWhitespace(int codePoint) => switch (codePoint) {
    0x09 || 0x0A || 0x0C || 0x0D || 0x20 || 0xA0 || 0x1680 => true,
    0x202F || 0x205F || 0x3000 => true,
    _ => codePoint >= 0x2000 && codePoint <= 0x200A,
  };

  /// Unicode punctuation: the P and S categories.
  static bool isUnicodePunctuation(int codePoint) {
    if (codePoint < 0x80) return isAsciiPunctuation(codePoint);
    return _inRanges(punctuationRanges, codePoint);
  }

  /// ASCII punctuation, and past ASCII the P categories alone, as
  /// cmark-gfm's autolinker reads punctuation.
  static bool isPunctuationNoSymbols(int codePoint) {
    if (codePoint < 0x80) return isAsciiPunctuation(codePoint);
    return _inRanges(punctuationOnlyRanges, codePoint);
  }

  static bool _inRanges(List<int> ranges, int codePoint) {
    var low = 0;
    var high = ranges.length ~/ 2 - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (codePoint < ranges[middle * 2]) {
        high = middle - 1;
        continue;
      }
      if (codePoint > ranges[middle * 2 + 1]) {
        low = middle + 1;
        continue;
      }
      return true;
    }
    return false;
  }

  /// The code point that ends at [end] (exclusive) in [text], or a line
  /// feed at the start of the text, as the flanking rules read it.
  static int codePointBefore(String text, int end, int start) {
    if (end <= start) return lineFeed;
    final unit = text.codeUnitAt(end - 1);
    final isLowSurrogate = unit >= 0xDC00 && unit <= 0xDFFF;
    if (isLowSurrogate && end - 2 >= start) {
      final high = text.codeUnitAt(end - 2);
      if (high >= 0xD800 && high <= 0xDBFF) {
        return 0x10000 + ((high - 0xD800) << 10) + (unit - 0xDC00);
      }
    }
    return unit;
  }

  /// The code point that starts at [index] in [text], or a line feed at
  /// its end.
  static int codePointAt(String text, int index, int end) {
    if (index >= end) return lineFeed;
    final unit = text.codeUnitAt(index);
    final isHighSurrogate = unit >= 0xD800 && unit <= 0xDBFF;
    if (isHighSurrogate && index + 1 < end) {
      final low = text.codeUnitAt(index + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        return 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
      }
    }
    return unit;
  }
}
