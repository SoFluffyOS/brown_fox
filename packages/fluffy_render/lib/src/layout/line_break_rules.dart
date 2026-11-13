import 'package:fluffy_css/fluffy_css.dart';

/// The part of the Unicode line breaking rules that text broken into lines
/// in Dart relies on: which characters are plain enough to shape and break
/// without a native paragraph, and where a line may not end. Anything in
/// doubt counts as a place a native paragraph could break, so the text is
/// left to one.
abstract final class LineBreakRules {
  /// Whether a line of text styled [style] may break between any two of
  /// its characters: `word-break: break-all` or `line-break: anywhere`.
  static bool breaksAll(ComputedStyle style) =>
      style.keywordOf(Prop.wordBreak) == Kw.breakAll ||
      style.keywordOf(Prop.lineBreak) == Kw.anywhere;

  /// Typographic punctuation outside Latin-1 that common fonts carry and
  /// that shapes and breaks as simply: curly quotes, en and em dashes, the
  /// ellipsis, the narrow no-break space, the word joiner and the trade
  /// mark sign.
  static const Set<int> _extra = {
    0x2018,
    0x2019,
    0x201C,
    0x201D,
    0x2013,
    0x2014,
    0x2026,
    0x202F,
    0x2060,
    0x2122,
  };

  /// Whether every character of [text] is printable Latin-1 or one of the
  /// typographic marks above: no control characters, soft hyphens or
  /// anything the bidi or shaping rules treat specially.
  static bool isPlain(String text) {
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit > 0xFF) {
        if (!_extra.contains(unit)) return false;
        continue;
      }
      if (unit < 0x20) return false;
      if (unit >= 0x7F && unit < 0xA0) return false;
      if (unit == 0xAD) return false;
    }
    return true;
  }

  /// Whether the rules allow a break inside [word]: after a hyphen, slash,
  /// question or exclamation mark, a dash or an ellipsis and the like, or
  /// before an opening bracket that follows punctuation. Letters, digits,
  /// quotes, brackets, no-break spaces and the punctuation that ends a
  /// clause hold together.
  static bool mayBreakInside(String word) {
    for (var index = 0; index < word.length - 1; index++) {
      final unit = word.codeUnitAt(index);
      final next = word.codeUnitAt(index + 1);
      // An opening bracket after punctuation or a closing bracket starts a
      // new chunk, as in a reference after a full stop: `word.[1]`.
      final opens = next == 0x28 || next == 0x5B;
      final afterPunctuation =
          unit == 0x2E ||
          unit == 0x2C ||
          unit == 0x3B ||
          unit == 0x3A ||
          unit == 0x29 ||
          unit == 0x5D;
      if (opens && afterPunctuation) return true;
      if (!_holds(unit)) return true;
    }
    return false;
  }

  /// Whether no break may follow [unit] inside a word.
  static bool _holds(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0xC0 && unit <= 0xFF && unit != 0xD7 && unit != 0xF7) ||
      unit == 0x2E ||
      unit == 0x2C ||
      unit == 0x3B ||
      unit == 0x3A ||
      unit == 0x27 ||
      unit == 0x22 ||
      unit == 0x28 ||
      unit == 0x29 ||
      unit == 0x5B ||
      unit == 0x5D ||
      unit == 0xA0 ||
      unit == 0x2018 ||
      unit == 0x2019 ||
      unit == 0x201C ||
      unit == 0x201D ||
      unit == 0x202F ||
      unit == 0x2060 ||
      unit == 0x2122;

  /// Whether the space between [before] and [word] is no place to break:
  /// the rules keep a closing bracket, `!`, `?`, `/`, the punctuation that
  /// ends a clause, a closing quote, a dash, an ellipsis and the no-break
  /// characters with what comes before them, even after a space, and an
  /// opening bracket or quote with what follows.
  static bool glued(String before, String word) {
    final first = word.codeUnitAt(0);
    final closes =
        first == 0x29 ||
        first == 0x5D ||
        first == 0x7D ||
        first == 0x21 ||
        first == 0x3F ||
        first == 0x2F ||
        first == 0x3B ||
        first == 0x2C ||
        first == 0x2E ||
        first == 0x3A ||
        first == 0x2019 ||
        first == 0x201D ||
        first == 0x2013 ||
        first == 0x2014 ||
        first == 0x2026 ||
        first == 0x202F ||
        first == 0x2060 ||
        first == 0xA0;
    if (closes) return true;
    final last = before.codeUnitAt(before.length - 1);
    return last == 0x28 ||
        last == 0x5B ||
        last == 0x7B ||
        last == 0x2018 ||
        last == 0x201C ||
        last == 0x2060 ||
        last == 0x202F ||
        last == 0xA0;
  }

  /// Whether a line may wrap after a space before [unit] in Chrome where
  /// the Unicode rules keep the space with it: a comma, full stop, colon,
  /// semicolon, closing parenthesis or bracket, slash or Arabic comma.
  /// Chrome wraps after any space.
  static bool wrapsBefore(int unit) => switch (unit) {
    0x2C || 0x2E || 0x3A || 0x3B || 0x29 || 0x5D || 0x2F || 0x060C => true,
    _ => false,
  };

  static const int _zeroWidthSpace = 0x200B;

  /// [text] with a zero-width space after each space a character of
  /// [wrapsBefore] follows, so the text engine may wrap there as Chrome
  /// does; a space that starts [text] is left alone.
  static String markSpaceWraps(String text) {
    var first = -1;
    for (var index = 1; index + 1 < text.length; index++) {
      if (_spaceWraps(text, index)) {
        first = index;
        break;
      }
    }
    if (first < 0) return text;
    final out = StringBuffer(text.substring(0, first + 1))
      ..writeCharCode(_zeroWidthSpace);
    for (var index = first + 1; index < text.length; index++) {
      out.writeCharCode(text.codeUnitAt(index));
      if (_spaceWraps(text, index)) out.writeCharCode(_zeroWidthSpace);
    }
    return out.toString();
  }

  /// Whether a mark follows the space at [index] of [text].
  static bool _spaceWraps(String text, int index) =>
      index > 0 &&
      index + 1 < text.length &&
      text.codeUnitAt(index) == 0x20 &&
      wrapsBefore(text.codeUnitAt(index + 1));

  static const int _wordJoiner = 0x2060;

  /// The character Chrome's line breaking puts after [unit], between it and
  /// [next], where the Unicode rules the text engine follows break otherwise,
  /// with [previous] the character before it (-1 for none): a word joiner
  /// where Chrome keeps the two together, a zero-width space where it lets
  /// a line wrap between them, or 0 where the rules agree.
  static int markAfter(int previous, int unit, int next) {
    final wordNext = _isAsciiWord(next);
    final joins = switch (unit) {
      0x2F || 0x21 || 0x7D || 0x7C || 0x5C => wordNext,
      0x24 => next == 0x28,
      _ => next == 0x5C && _isAsciiWord(unit),
    };
    if (joins) return _wordJoiner;
    final wrapsBeforeBracket =
        next == 0x28 &&
        _isAsciiWord(previous) &&
        switch (unit) {
          0x26 || 0x2A || 0x3D || 0x23 || 0x7E || 0x22 => true,
          _ => false,
        };
    final wordInitialHyphen =
        unit == 0x2D && previous == 0x20 && _isAsciiLetter(next);
    // A hyphen between a word and a number, as in `978-1617290862`.
    final hyphenBeforeDigit =
        unit == 0x2D && _isAsciiWord(previous) && _isAsciiDigit(next);
    // A closing bracket and an opening one after it, as two references
    // in `[21][31]`.
    final betweenBrackets =
        (unit == 0x29 || unit == 0x5D || unit == 0x7D) &&
        (next == 0x28 || next == 0x5B || next == 0x7B);
    final wraps =
        wrapsBeforeBracket ||
        wordInitialHyphen ||
        hyphenBeforeDigit ||
        betweenBrackets;
    if (wraps) {
      return _zeroWidthSpace;
    }
    return 0;
  }

  /// The characters a mark of [markAfter] may follow or come before.
  static final RegExp _mayPair = RegExp(r'[/!}|\\$&*=#~"\-)\]]');

  /// [text] with the marks of [markAfter] between its characters.
  static String markPairs(String text) {
    if (!_mayPair.hasMatch(text)) return text;
    var first = -1;
    for (var index = 0; index + 1 < text.length; index++) {
      if (_markAt(text, index) != 0) {
        first = index;
        break;
      }
    }
    if (first < 0) return text;
    final out = StringBuffer(text.substring(0, first));
    for (var index = first; index < text.length; index++) {
      out.writeCharCode(text.codeUnitAt(index));
      final mark = _markAt(text, index);
      if (mark != 0) out.writeCharCode(mark);
    }
    return out.toString();
  }

  /// For text that does not wrap in a paragraph that does, as an inline
  /// box under `white-space: nowrap`: a word joiner after each ASCII mark
  /// the Unicode rules let a line break after, such as a hyphen or a slash,
  /// and between ideographs, so the text engine keeps the box on one line.
  static String keepWhole(String text) {
    StringBuffer? out;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      final next = switch (index + 1 < text.length) {
        true => text.codeUnitAt(index + 1),
        false => -1,
      };
      if (!joinsAfter(unit, next)) {
        out?.writeCharCode(unit);
        continue;
      }
      (out ??= StringBuffer(text.substring(0, index)))
        ..writeCharCode(unit)
        ..writeCharCode(_wordJoiner);
    }
    return keepWords(out?.toString() ?? text);
  }

  /// Whether [keepWhole] writes a word joiner after [unit], before [next]
  /// (-1 at the end). A no-break space holds the text before it, but not a
  /// vertical bar or a hyphen, after which a line may still break before
  /// it (UAX #14 LB12a), so these keep their joiner.
  static bool joinsAfter(int unit, int next) =>
      unit < 0x80 &&
      unit != 0x20 &&
      !_holds(unit) &&
      next > 0x20 &&
      (next != 0xA0 || unit == 0x7C || unit == 0x2D);

  /// How many word joiners [keepWhole] writes in [text] before offset [end].
  static int wholeBefore(String text, int end) {
    var joins = 0;
    final stop = end < text.length ? end : text.length;
    for (var index = 0; index < stop; index++) {
      final unit = text.codeUnitAt(index);
      final next = switch (index + 1 < text.length) {
        true => text.codeUnitAt(index + 1),
        false => -1,
      };
      if (joinsAfter(unit, next)) joins++;
      if (index > 0 && joinsIdeographs(text.codeUnitAt(index - 1), unit)) {
        joins++;
      }
    }
    return joins;
  }

  /// For `word-break: keep-all`: a word joiner between two letters or
  /// digits when either is Chinese, Japanese or Korean, where the Unicode
  /// rules the text engine follows would let a line break, so lines end only
  /// at spaces and punctuation.
  static String keepWords(String text) {
    var joins = false;
    for (var index = 1; index < text.length && !joins; index++) {
      joins = joinsIdeographs(
        text.codeUnitAt(index - 1),
        text.codeUnitAt(index),
      );
    }
    if (!joins) return text;
    final out = StringBuffer()..writeCharCode(text.codeUnitAt(0));
    for (var index = 1; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (joinsIdeographs(text.codeUnitAt(index - 1), unit)) {
        out.write('\u2060');
      }
      out.writeCharCode(unit);
    }
    return out.toString();
  }

  /// Whether [keepWords] writes a word joiner between [before] and
  /// [after].
  static bool joinsIdeographs(int before, int after) {
    final ideographic = _isIdeographic(before) || _isIdeographic(after);
    return ideographic && _isWordUnit(before) && _isWordUnit(after);
  }

  /// Whether [unit] is Hangul, kana or a CJK ideograph, which [keepWords]
  /// keeps together.
  static bool isIdeographic(int unit) => _isIdeographic(unit);

  /// Hangul, kana and CJK ideographs, which break anywhere unless kept.
  static bool _isIdeographic(int unit) =>
      (unit >= 0xAC00 && unit <= 0xD7A3) ||
      (unit >= 0x1100 && unit <= 0x11FF) ||
      (unit >= 0x3130 && unit <= 0x318F) ||
      (unit >= 0x3040 && unit <= 0x30FF) ||
      (unit >= 0x3400 && unit <= 0x4DBF) ||
      (unit >= 0x4E00 && unit <= 0x9FFF) ||
      (unit >= 0xF900 && unit <= 0xFAFF);

  static bool _isWordUnit(int unit) =>
      _isIdeographic(unit) ||
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A);

  /// How many word joiners [keepWords] writes in the text [markPairs] makes
  /// of [text] before offset [end]: none where a mark stands between two
  /// characters.
  static int keptBefore(String text, int end) {
    var joins = 0;
    final stop = end < text.length ? end : text.length;
    for (var index = 1; index < stop; index++) {
      final joined = joinsIdeographs(
        text.codeUnitAt(index - 1),
        text.codeUnitAt(index),
      );
      if (joined && _markAt(text, index - 1) == 0) joins++;
    }
    return joins;
  }

  /// How many marks [markPairs] writes in [text] before offset [end].
  static int marksBefore(String text, int end) {
    if (!_mayPair.hasMatch(text)) return 0;
    var marks = 0;
    final stop = end < text.length ? end : text.length;
    for (var index = 0; index < stop; index++) {
      if (_markAt(text, index) != 0) marks++;
    }
    return marks;
  }

  static int _markAt(String text, int index) {
    if (index + 1 >= text.length) return 0;
    // A space that starts the text may be the end of the text before or of
    // nothing: no mark counts on it.
    final previous = switch (index > 1 ||
        (index == 1 && text.codeUnitAt(0) != 0x20)) {
      true => text.codeUnitAt(index - 1),
      false => -1,
    };
    return markAfter(
      previous,
      text.codeUnitAt(index),
      text.codeUnitAt(index + 1),
    );
  }

  static bool _isAsciiLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);

  static bool _isAsciiDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static bool _isAsciiWord(int unit) =>
      _isAsciiLetter(unit) || _isAsciiDigit(unit);
}
