/// A piece of text between two boundaries.
typedef Segment = ({int start, int end, bool wordLike});

/// Text boundaries after Unicode's rules for graphemes, words and
/// sentences (UAX 29), simplified to what pages need.
abstract final class Segmenter {
  static List<Segment> graphemes(String text) {
    final out = <Segment>[];
    var index = 0;
    while (index < text.length) {
      final end = _graphemeEnd(text, index);
      out.add((start: index, end: end, wordLike: false));
      index = end;
    }
    return out;
  }

  static int _runeAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    if (unit >= 0xD800 && unit <= 0xDBFF && index + 1 < text.length) {
      final low = text.codeUnitAt(index + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        return 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
      }
    }
    return unit;
  }

  static int _width(int rune) => switch (rune > 0xFFFF) {
    true => 2,
    false => 1,
  };

  static bool _extend(int r) =>
      r >= 0x0300 && r <= 0x036F ||
      r >= 0x0483 && r <= 0x0489 ||
      r >= 0x0591 && r <= 0x05BD ||
      r >= 0x064B && r <= 0x065F ||
      r == 0x0670 ||
      r >= 0x0900 && r <= 0x0903 ||
      r >= 0x093A && r <= 0x094F ||
      r >= 0x0E31 && r <= 0x0E3A && r != 0x0E32 && r != 0x0E33 ||
      r >= 0x0E47 && r <= 0x0E4E ||
      r >= 0x1AB0 && r <= 0x1AFF ||
      r >= 0x1DC0 && r <= 0x1DFF ||
      r == 0x200C ||
      r == 0x200D ||
      r >= 0x20D0 && r <= 0x20FF ||
      r >= 0x3099 && r <= 0x309A ||
      r >= 0xFE00 && r <= 0xFE0F ||
      r >= 0xFE20 && r <= 0xFE2F ||
      r >= 0x1F3FB && r <= 0x1F3FF ||
      r >= 0xE0020 && r <= 0xE007F ||
      r >= 0xE0100 && r <= 0xE01EF;

  static bool _pictographic(int r) =>
      r >= 0x1F300 && r <= 0x1FAFF ||
      r >= 0x2600 && r <= 0x27BF ||
      r >= 0x1F000 && r <= 0x1F2FF ||
      r >= 0x2190 && r <= 0x21FF ||
      r >= 0x2300 && r <= 0x23FF ||
      r >= 0x2B00 && r <= 0x2BFF ||
      r == 0x00A9 ||
      r == 0x00AE ||
      r == 0x203C ||
      r == 0x2049 ||
      r == 0x2122 ||
      r == 0x2139 ||
      r == 0x3030 ||
      r == 0x303D;

  static bool _regional(int r) => r >= 0x1F1E6 && r <= 0x1F1FF;

  static int _hangul(int r) {
    if (r >= 0x1100 && r <= 0x115F || r >= 0xA960 && r <= 0xA97C) return 1; // L
    if (r >= 0x1160 && r <= 0x11A7 || r >= 0xD7B0 && r <= 0xD7C6) return 2; // V
    if (r >= 0x11A8 && r <= 0x11FF || r >= 0xD7CB && r <= 0xD7FB) return 3; // T
    if (r >= 0xAC00 && r <= 0xD7A3) {
      return switch ((r - 0xAC00) % 28 == 0) {
        true => 4, // LV
        false => 5, // LVT
      };
    }
    return 0;
  }

  static int _graphemeEnd(String text, int start) {
    var rune = _runeAt(text, start);
    var index = start + _width(rune);
    if (rune == 0x0D && index < text.length && text.codeUnitAt(index) == 0x0A) {
      return index + 1;
    }
    if (rune < 0x20 || rune == 0x7F) return index;
    var regionalCount = switch (_regional(rune)) {
      true => 1,
      false => 0,
    };
    var previousHangul = _hangul(rune);
    var afterJoiner = false;
    var pictographic = _pictographic(rune);
    while (index < text.length) {
      final next = _runeAt(text, index);
      final step = _width(next);
      if (_extend(next)) {
        afterJoiner = next == 0x200D;
        index += step;
        continue;
      }
      if (afterJoiner && pictographic && _pictographic(next)) {
        afterJoiner = false;
        index += step;
        continue;
      }
      if (_regional(next) && regionalCount == 1) {
        regionalCount = 2;
        index += step;
        continue;
      }
      final hangul = _hangul(next);
      if (hangul != 0 && previousHangul != 0) {
        final joins = switch (previousHangul) {
          1 => hangul == 1 || hangul == 2 || hangul == 4 || hangul == 5,
          2 || 4 => hangul == 2 || hangul == 3,
          3 || 5 => hangul == 3,
          _ => false,
        };
        if (joins) {
          previousHangul = hangul;
          index += step;
          continue;
        }
      }
      break;
    }
    return index;
  }

  static bool _letter(int r) =>
      RegExp(r'\p{L}|\p{M}', unicode: true).hasMatch(String.fromCharCode(r));

  static bool _digit(int r) =>
      RegExp(r'\p{Nd}', unicode: true).hasMatch(String.fromCharCode(r));

  static bool _ideograph(int r) =>
      r >= 0x4E00 && r <= 0x9FFF ||
      r >= 0x3400 && r <= 0x4DBF ||
      r >= 0x20000 && r <= 0x2A6DF ||
      r >= 0x3040 && r <= 0x309F ||
      r >= 0xF900 && r <= 0xFAFF;

  static bool _katakana(int r) => r >= 0x30A0 && r <= 0x30FF;

  static bool _space(int r) =>
      r == 0x20 ||
      r == 0x09 ||
      r == 0xA0 ||
      r >= 0x2000 && r <= 0x200A ||
      r == 0x3000;

  static List<Segment> words(String text) {
    final out = <Segment>[];
    var index = 0;
    while (index < text.length) {
      final rune = _runeAt(text, index);
      final first = index;
      if (_space(rune)) {
        var end = index + 1;
        while (end < text.length && _space(_runeAt(text, end))) {
          end++;
        }
        out.add((start: first, end: end, wordLike: false));
        index = end;
        continue;
      }
      if (_ideograph(rune) && !_katakana(rune)) {
        final end = _graphemeEnd(text, index);
        out.add((start: first, end: end, wordLike: true));
        index = end;
        continue;
      }
      if (_katakana(rune)) {
        var end = index + 1;
        while (end < text.length && _katakana(_runeAt(text, end))) {
          end++;
        }
        out.add((start: first, end: end, wordLike: true));
        index = end;
        continue;
      }
      if (_letter(rune) || _digit(rune)) {
        var end = index + _width(rune);
        while (end < text.length) {
          final next = _runeAt(text, end);
          if (_letter(next) || _digit(next) || next == 0x5F || _extend(next)) {
            end += _width(next);
            continue;
          }
          // Apostrophes, periods and colons inside a word, commas and
          // periods inside a number.
          if (end + 1 < text.length) {
            final after = _runeAt(text, end + _width(next));
            final before = _runeAt(text, _previousStart(text, end));
            final lettersAround = _letter(before) && _letter(after);
            final digitsAround = _digit(before) && _digit(after);
            final midLetter =
                next == 0x27 ||
                next == 0x2019 ||
                next == 0x2E ||
                next == 0x3A ||
                next == 0xB7;
            final midNumber =
                next == 0x2C || next == 0x2E || next == 0x3B || next == 0x27;
            if (lettersAround && midLetter && next != 0x3A ||
                digitsAround && midNumber) {
              end += _width(next);
              continue;
            }
          }
          break;
        }
        out.add((start: first, end: end, wordLike: true));
        index = end;
        continue;
      }
      final end = _graphemeEnd(text, index);
      out.add((start: first, end: end, wordLike: false));
      index = end;
    }
    return out;
  }

  static int _previousStart(String text, int end) {
    var back = end - 1;
    final unit = text.codeUnitAt(back);
    if (unit >= 0xDC00 && unit <= 0xDFFF && back > 0) back--;
    return back;
  }

  static List<Segment> sentences(String text) {
    final out = <Segment>[];
    var start = 0;
    var index = 0;
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      final paragraph =
          unit == 0x0A || unit == 0x0D || unit == 0x2029 || unit == 0x85;
      if (paragraph) {
        var end = index + 1;
        if (unit == 0x0D && end < text.length && text.codeUnitAt(end) == 0x0A) {
          end++;
        }
        out.add((start: start, end: end, wordLike: false));
        start = end;
        index = end;
        continue;
      }
      final terminator =
          unit == 0x2E ||
          unit == 0x21 ||
          unit == 0x3F ||
          unit == 0x3002 ||
          unit == 0xFF01 ||
          unit == 0xFF1F ||
          unit == 0x2026;
      if (!terminator) {
        index++;
        continue;
      }
      var end = index + 1;
      while (end < text.length) {
        final next = text.codeUnitAt(end);
        if (next == 0x2E || next == 0x21 || next == 0x3F || next == 0x2026) {
          end++;
        } else {
          break;
        }
      }
      while (end < text.length && '"\')]}»”’'.contains(text[end])) {
        end++;
      }
      final cjk = unit == 0x3002 || unit == 0xFF01 || unit == 0xFF1F;
      var spaces = end;
      while (spaces < text.length && _space(text.codeUnitAt(spaces))) {
        spaces++;
      }
      final atEnd = spaces >= text.length;
      final hadSpace = spaces > end;
      if (!cjk && !atEnd && !hadSpace) {
        index = end;
        continue;
      }
      if (!cjk && unit == 0x2E && !atEnd) {
        final following = String.fromCharCode(_runeAt(text, spaces));
        if (following != following.toUpperCase() ||
            RegExp(r'\d').hasMatch(following)) {
          index = spaces;
          continue;
        }
      }
      final cut = switch (cjk) {
        true => end,
        false => spaces,
      };
      out.add((start: start, end: cut, wordLike: false));
      start = cut;
      index = cut;
    }
    if (start < text.length) {
      out.add((start: start, end: text.length, wordLike: false));
    }
    return out;
  }
}
