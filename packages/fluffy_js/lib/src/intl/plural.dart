/// CLDR plural categories for the languages `Intl.PluralRules` knows.
abstract final class PluralRules {
  /// The category of [number] in [language], for cardinal or ordinal use.
  /// [integer] is the whole part's value and [fraction] says whether the
  /// number has visible fraction digits.
  static String select(
    String language,
    num number, {
    required bool ordinal,
    bool visibleFraction = false,
  }) {
    final value = number.abs();
    final isInteger = value == value.truncateToDouble() && !visibleFraction;
    final i = value.truncate();
    if (ordinal) return _ordinal(language, i, isInteger);
    return _cardinal(language, i, isInteger, value);
  }

  static String _ordinal(String language, int i, bool isInteger) {
    if (language != 'en') {
      return switch (language) {
        'fr' => switch (isInteger && i == 1) {
          true => 'one',
          false => 'other',
        },
        'it' => switch (i == 11 || i == 8 || i == 80 || i == 800) {
          true => 'many',
          false => 'other',
        },
        'sv' => switch (i % 10 == 1 || i % 10 == 2) {
          true => switch (i % 100 == 11 || i % 100 == 12) {
            true => 'other',
            false => 'one',
          },
          false => 'other',
        },
        _ => 'other',
      };
    }
    if (!isInteger) return 'other';
    final ten = i % 10;
    final hundred = i % 100;
    if (ten == 1 && hundred != 11) return 'one';
    if (ten == 2 && hundred != 12) return 'two';
    if (ten == 3 && hundred != 13) return 'few';
    return 'other';
  }

  static String _cardinal(String language, int i, bool isInteger, num value) {
    switch (language) {
      case 'ja' || 'zh' || 'ko' || 'vi' || 'th' || 'id' || 'ms' || 'tr_':
        return 'other';
      case 'fr' || 'pt':
        if (i == 0 || i == 1) return 'one';
        if (isInteger && i != 0 && i % 1000000 == 0) return 'many';
        return 'other';
      case 'es' || 'it' || 'ca':
        if (isInteger && i == 1) return 'one';
        if (isInteger && i != 0 && i % 1000000 == 0) return 'many';
        return 'other';
      case 'ru' || 'uk' || 'be':
        if (!isInteger) return 'other';
        final ten = i % 10;
        final hundred = i % 100;
        if (ten == 1 && hundred != 11) return 'one';
        if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) {
          return 'few';
        }
        return 'many';
      case 'pl':
        if (!isInteger) return 'other';
        if (i == 1) return 'one';
        final ten = i % 10;
        final hundred = i % 100;
        if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) {
          return 'few';
        }
        return 'many';
      case 'cs' || 'sk':
        if (!isInteger) return 'many';
        if (i == 1) return 'one';
        if (i >= 2 && i <= 4) return 'few';
        return 'other';
      case 'ar':
        if (!isInteger) return 'other';
        if (i == 0) return 'zero';
        if (i == 1) return 'one';
        if (i == 2) return 'two';
        final hundred = i % 100;
        if (hundred >= 3 && hundred <= 10) return 'few';
        if (hundred >= 11) return 'many';
        return 'other';
      default:
        if (isInteger && i == 1) return 'one';
        return 'other';
    }
  }

  /// The categories a language uses, in CLDR order.
  static List<String> categories(String language, {required bool ordinal}) {
    if (ordinal) {
      return switch (language) {
        'en' => const ['one', 'two', 'few', 'other'],
        'fr' => const ['one', 'other'],
        'it' => const ['many', 'other'],
        'sv' => const ['one', 'other'],
        _ => const ['other'],
      };
    }
    return switch (language) {
      'ja' || 'zh' || 'ko' || 'vi' || 'th' || 'id' || 'ms' => const ['other'],
      'fr' || 'pt' || 'es' || 'it' || 'ca' => const ['one', 'many', 'other'],
      'ru' || 'uk' || 'be' || 'pl' => const ['one', 'few', 'many', 'other'],
      'cs' || 'sk' => const ['one', 'few', 'many', 'other'],
      'ar' => const ['zero', 'one', 'two', 'few', 'many', 'other'],
      _ => const ['one', 'other'],
    };
  }
}
