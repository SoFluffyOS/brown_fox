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
        final out = StringBuffer();
        var startsWord = true;
        for (var index = 0; index < text.length; index++) {
          final char = text[index];
          final isWordChar = char.trim().isNotEmpty;
          out.write(switch (startsWord && isWordChar) {
            true => char.toUpperCase(),
            false => char,
          });
          startsWord = !isWordChar;
        }
        return out.toString();
    }
    return text;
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
