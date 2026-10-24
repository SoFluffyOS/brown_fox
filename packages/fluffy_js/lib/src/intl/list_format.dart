/// `Intl.ListFormat` patterns: how a language joins the items of a list.
abstract final class ListPatterns {
  /// The joined list for [items].
  static String join(
    List<String> items, {
    required String language,
    required String region,
    required String type,
    required String style,
  }) {
    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    final words = _words(language, region, type, style);
    final middle = words.middle;
    if (items.length == 2) {
      return '${items[0]}${words.pair}${items[1]}';
    }
    final buffer = StringBuffer(items.first);
    for (var index = 1; index < items.length - 1; index++) {
      buffer
        ..write(middle)
        ..write(items[index]);
    }
    buffer
      ..write(words.end)
      ..write(items.last);
    return buffer.toString();
  }

  static ({String pair, String middle, String end}) _words(
    String language,
    String region,
    String type,
    String style,
  ) {
    if (type == 'unit') {
      return switch (style) {
        'narrow' => (pair: ' ', middle: ' ', end: ' '),
        _ => (pair: ', ', middle: ', ', end: ', '),
      };
    }
    final disjunction = type == 'disjunction';
    switch (language) {
      case 'en':
        final oxford =
            region != 'GB' &&
            region != 'AU' &&
            region != 'IE' &&
            region != 'NZ';
        if (disjunction) {
          return (pair: ' or ', middle: ', ', end: ', or ');
        }
        return switch (style) {
          'short' => (pair: ' & ', middle: ', ', end: ', & '),
          'narrow' => (pair: ', ', middle: ', ', end: ', '),
          _ => (
            pair: ' and ',
            middle: ', ',
            end: switch (oxford) {
              true => ', and ',
              false => ' and ',
            },
          ),
        };
      case 'de':
        final word = switch (disjunction) {
          true => 'oder',
          false => 'und',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'fr':
        final word = switch (disjunction) {
          true => 'ou',
          false => 'et',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'es':
        final word = switch (disjunction) {
          true => 'o',
          false => 'y',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'it':
        final word = switch (disjunction) {
          true => 'o',
          false => 'e',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'pt':
        final word = switch (disjunction) {
          true => 'ou',
          false => 'e',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'nl':
        final word = switch (disjunction) {
          true => 'of',
          false => 'en',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'sv':
        final word = switch (disjunction) {
          true => 'eller',
          false => 'och',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'ru':
        final word = switch (disjunction) {
          true => 'или',
          false => 'и',
        };
        return (pair: ' $word ', middle: ', ', end: ' $word ');
      case 'ja' || 'zh':
        final word = switch (language == 'ja') {
          true => switch (disjunction) {
            true => 'または',
            false => 'および',
          },
          false => switch (disjunction) {
            true => '或',
            false => '和',
          },
        };
        return (pair: word, middle: '、', end: word);
      default:
        return disjunction
            ? (pair: ' or ', middle: ', ', end: ', or ')
            : (pair: ' and ', middle: ', ', end: ', and ');
    }
  }
}
