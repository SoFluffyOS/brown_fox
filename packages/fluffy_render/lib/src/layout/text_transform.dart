import 'package:fluffy_css/fluffy_css.dart';

/// The text a `text-transform` keyword shows, for a control's value or
/// label, which is one text of its own.
abstract final class TextTransform {
  /// [text] as [transform] (`Kw.uppercase`, `Kw.lowercase`,
  /// `Kw.capitalize`) shows it; any other keyword leaves it as it is.
  static String apply(String text, int transform) {
    switch (transform) {
      case Kw.uppercase:
        return upper(text);
      case Kw.lowercase:
        return lower(text);
      case Kw.capitalize:
        return capitalize(text);
    }
    return text;
  }

  /// [text] with the first letter of each word in its title case, as
  /// Chrome capitalizes: it finds words as ICU breaks them, over the text
  /// with the character before it, [previous], in front. A word starts after
  /// white space and after punctuation or a symbol; letters stay one word
  /// across an apostrophe or a middle dot between them (`O'neil`), an
  /// underscore keeps letters and digits together, digits run on into
  /// letters (`3d`), and a soft hyphen or a combining mark is part of the
  /// letter before it. A full stop or a colon starts a word (`A.B`, `E:F`),
  /// as Chrome has it. Each character keeps its place: one with no title
  /// case of a single character (`ß`, `ﬁ`) stays as it is. A [turkic] text
  /// writes `i` as `İ`.
  static String capitalize(
    String text, {
    int previous = 0x20,
    bool turkic = false,
  }) {
    var state = switch (_kindOf(previous)) {
      _Kind.letter => _Kind.letter,
      _Kind.digit => _Kind.digit,
      _Kind.connector => _Kind.connector,
      _ => _Kind.other,
    };
    StringBuffer? out;
    var copied = 0;
    var index = 0;
    while (index < text.length) {
      final rune = _runeAt(text, index);
      final width = switch (rune >= 0x10000) {
        true => 2,
        false => 1,
      };
      final kind = _kindOf(rune);
      final starts = switch (kind) {
        _Kind.letter => state == _Kind.other || state == _Kind.midAfterDigit,
        _Kind.digit => state == _Kind.other || state == _Kind.mid,
        _ => false,
      };
      state = switch (kind) {
        _Kind.letter || _Kind.digit || _Kind.connector => kind,
        _Kind.mid => switch (state) {
          _Kind.letter => _Kind.mid,
          _Kind.digit => _Kind.midAfterDigit,
          _ => _Kind.other,
        },
        _Kind.extend => state,
        _ => _Kind.other,
      };
      if (starts) {
        final title = _titleOf(rune, turkic);
        if (title != rune) {
          final buffer = out ??= StringBuffer();
          buffer
            ..write(text.substring(copied, index))
            ..writeCharCode(title);
          copied = index + width;
        }
      }
      index += width;
    }
    final buffer = out;
    if (buffer == null) return text;
    buffer.write(text.substring(copied));
    return buffer.toString();
  }

  /// The code point of [text] at [index], a surrogate pair as one.
  static int _runeAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    if (unit < 0xD800 || unit > 0xDBFF || index + 1 >= text.length) {
      return unit;
    }
    final low = text.codeUnitAt(index + 1);
    if (low < 0xDC00 || low > 0xDFFF) return unit;
    return 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
  }

  /// The title case of [rune] when it is one character as long as [rune],
  /// else [rune].
  static int _titleOf(int rune, bool turkic) {
    switch (rune) {
      case 0x01C4 || 0x01C5 || 0x01C6:
        return 0x01C5;
      case 0x01C7 || 0x01C8 || 0x01C9:
        return 0x01C8;
      case 0x01CA || 0x01CB || 0x01CC:
        return 0x01CB;
      case 0x01F1 || 0x01F2 || 0x01F3:
        return 0x01F2;
      case 0x69 when turkic:
        return 0x0130;
    }
    if (rune < 0x80) {
      return switch (rune >= 0x61 && rune <= 0x7A) {
        true => rune - 0x20,
        false => rune,
      };
    }
    final char = String.fromCharCode(rune);
    final upper = char.toUpperCase();
    if (upper.length != char.length) return rune;
    final mapped = _runeAt(upper, 0);
    return switch (mapped >= 0x10000 || upper.length == 1) {
      true => mapped,
      false => rune,
    };
  }

  /// What [rune] is to the word breaks capitalize finds (ICU's word
  /// break property, as far as it tells a word's start).
  static _Kind _kindOf(int rune) {
    if (rune < 0x80) {
      return switch (rune) {
        >= 0x61 && <= 0x7A || >= 0x41 && <= 0x5A => _Kind.letter,
        >= 0x30 && <= 0x39 => _Kind.digit,
        0x5F => _Kind.connector,
        0x27 => _Kind.mid,
        _ => _Kind.other,
      };
    }
    return switch (rune) {
      0xAA || 0xB5 || 0xBA => _Kind.letter,
      0xAD => _Kind.extend,
      0xB7 => _Kind.mid,
      < 0xC0 || 0xD7 || 0xF7 => _Kind.other,
      < 0x0300 => _Kind.letter,
      <= 0x036F => _Kind.extend,
      0x037E || 0x0589 || 0x05BE || 0x05C0 || 0x05C3 || 0x05C6 => _Kind.other,
      0x0387 || 0x055F || 0x05F4 => _Kind.mid,
      >= 0x055A && <= 0x055E => _Kind.other,
      0x060C || 0x060D || 0x061B || 0x061F || 0x06D4 => _Kind.other,
      >= 0x066A && <= 0x066D => _Kind.other,
      0x0964 || 0x0965 || 0x0E4F || 0x0E5A || 0x0E5B => _Kind.other,
      0x1680 => _Kind.other,
      >= 0x1AB0 && <= 0x1AFF || >= 0x1DC0 && <= 0x1DFF => _Kind.extend,
      0x200B => _Kind.other,
      >= 0x200C && <= 0x200F => _Kind.extend,
      0x2018 || 0x2019 || 0x2024 || 0x2027 => _Kind.mid,
      >= 0x202A && <= 0x202E => _Kind.extend,
      0x202F || 0x203F || 0x2040 || 0x2054 => _Kind.connector,
      >= 0x2060 && <= 0x206F => _Kind.extend,
      >= 0x2000 && <= 0x20CF => _Kind.other,
      >= 0x20D0 && <= 0x20FF => _Kind.extend,
      >= 0x2100 && <= 0x214F => _Kind.other,
      >= 0x2190 && <= 0x2BFF || >= 0x2E00 && <= 0x2E7F => _Kind.other,
      0x3005 => _Kind.letter,
      >= 0x3000 && <= 0x303F => _Kind.other,
      >= 0xFE00 && <= 0xFE0F || >= 0xFE20 && <= 0xFE2F => _Kind.extend,
      0xFE13 || 0xFE52 || 0xFF07 => _Kind.mid,
      0xFE33 || 0xFE34 || >= 0xFE4D && <= 0xFE4F || 0xFF3F => _Kind.connector,
      >= 0xFE10 && <= 0xFE6F => _Kind.other,
      0xFEFF => _Kind.extend,
      >= 0xFF01 && <= 0xFF0F || >= 0xFF1A && <= 0xFF20 => _Kind.other,
      >= 0xFF3B && <= 0xFF40 || >= 0xFF5B && <= 0xFF65 => _Kind.other,
      >= 0xFFF0 && <= 0xFFFF => _Kind.other,
      >= 0x1F000 && <= 0x1FAFF => _Kind.other,
      >= 0xE0000 && <= 0xE0FFF => _Kind.extend,
      _ => _Kind.letter,
    };
  }

  /// [text] in capitals, a letter that has no capital of its own written as
  /// the letters Unicode's SpecialCasing gives it (`ß` as `SS`), as Chrome
  /// writes it.
  /// A [turkic] text, Turkish or Azerbaijani, writes `i` as `İ`.
  static String upper(String text, {bool turkic = false}) {
    final plain = switch (turkic) {
      true => text.replaceAll('i', '\u0130').toUpperCase(),
      false => text.toUpperCase(),
    };
    if (!_hasSpecial(plain)) return plain;
    final out = StringBuffer();
    for (final rune in plain.runes) {
      out.write(_upper[rune] ?? String.fromCharCode(rune));
    }
    return out.toString();
  }

  /// [text] in small letters, `İ` as `i` with its dot above kept.
  /// A [turkic] text writes `I` as `ı` and `İ` as `i`.
  static String lower(String text, {bool turkic = false}) {
    if (turkic) {
      return text
          .replaceAll('I', '\u0131')
          .replaceAll('\u0130', 'i')
          .toLowerCase();
    }
    if (!text.contains('\u0130')) return text.toLowerCase();
    return text.replaceAll('\u0130', 'i\u0307').toLowerCase();
  }

  /// Whether [text] holds a letter i or I that Turkish cases otherwise.
  static bool hasDottedI(String text) {
    for (var index = 0; index < text.length; index++) {
      switch (text.codeUnitAt(index)) {
        case 0x69 || 0x49 || 0x0130:
          return true;
      }
    }
    return false;
  }

  /// Whether the `lang` [declared] names Turkish or Azerbaijani, whose i
  /// and I are two letters, dotted and dotless.
  static bool isTurkic(String declared) {
    final language = declared.trim().toLowerCase();
    return language == 'tr' ||
        language == 'az' ||
        language.startsWith('tr-') ||
        language.startsWith('az-');
  }

  /// How many more code units than the one [unit] takes its capitals take.
  static int upperExtra(int unit) => switch (_upper[unit]) {
    final mapped? => mapped.length - 1,
    null => 0,
  };

  /// How many more code units than the one [unit] takes its small letters.
  static int lowerExtra(int unit) => switch (unit) {
    0x0130 => 1,
    _ => 0,
  };

  static bool _hasSpecial(String text) {
    for (var index = 0; index < text.length; index++) {
      if (_upper.containsKey(text.codeUnitAt(index))) return true;
    }
    return false;
  }

  /// SpecialCasing's unconditional capitals that take more than one
  /// character, for the letters the platform leaves as they are.
  static const Map<int, String> _upper = {
    0x00DF: 'SS',
    0x0149: '\u02BCN',
    0x01F0: 'J\u030C',
    0x0390: '\u0399\u0308\u0301',
    0x03B0: '\u03A5\u0308\u0301',
    0x0587: '\u0535\u0552',
    0x1E96: 'H\u0331',
    0x1E97: 'T\u0308',
    0x1E98: 'W\u030A',
    0x1E99: 'Y\u030A',
    0x1E9A: 'A\u02BE',
    0xFB00: 'FF',
    0xFB01: 'FI',
    0xFB02: 'FL',
    0xFB03: 'FFI',
    0xFB04: 'FFL',
    0xFB05: 'ST',
    0xFB06: 'ST',
    0xFB13: '\u0544\u0546',
    0xFB14: '\u0544\u0535',
    0xFB15: '\u0544\u053B',
    0xFB16: '\u054E\u0546',
    0xFB17: '\u0544\u053D',
  };
}

/// What a character is to the word breaks `capitalize` finds, and the state
/// of the walk over a text, which also tells a quote or middle dot after a
/// letter ([mid]) or after a digit ([midAfterDigit]).
enum _Kind { letter, digit, connector, mid, midAfterDigit, extend, other }
