/// BCP 47 language tags the way `Intl` treats them: canonical spelling and a
/// fallback to a locale it has data for.
abstract final class Locales {
  /// Languages `Intl` formats natively; every other tag resolves to English.
  static const supported = {
    'en',
    'de',
    'fr',
    'es',
    'it',
    'pt',
    'ru',
    'nl',
    'sv',
    'pl',
    'tr',
    'ja',
    'zh',
    'ko',
    'hi',
    'da',
    'nb',
    'no',
    'fi',
    'cs',
    'sk',
    'uk',
    'bg',
    'el',
    'he',
    'ar',
    'th',
    'vi',
    'id',
    'ms',
    'ro',
    'hu',
    'hr',
    'sl',
    'sr',
    'lt',
    'lv',
    'et',
    'ca',
    'eu',
    'gl',
    'af',
    'sw',
    'fa',
    'bn',
    'ta',
    'te',
    'mr',
    'ur',
    'fil',
    'is',
    'ga',
    'cy',
    'sq',
    'mk',
    'bs',
  };

  static final _tag = RegExp(
    r'^[a-zA-Z]{2,3}(-[a-zA-Z]{4})?(-([a-zA-Z]{2}|\d{3}))?(-([a-zA-Z0-9]{5,8}|\d[a-zA-Z0-9]{3}))*(-[a-wy-zA-WY-Z0-9](-[a-zA-Z0-9]{2,8})+)*$',
  );

  /// The canonical form of [tag], or `null` when it is not a language tag.
  static String? canonical(String tag) {
    if (!_tag.hasMatch(tag)) return null;
    final parts = tag.split('-');
    final out = <String>[parts.first.toLowerCase()];
    var inExtension = false;
    for (var index = 1; index < parts.length; index++) {
      final part = parts[index];
      if (part.length == 1) inExtension = true;
      if (inExtension) {
        out.add(part.toLowerCase());
        continue;
      }
      if (part.length == 4 && RegExp(r'^[a-zA-Z]+$').hasMatch(part)) {
        out.add('${part[0].toUpperCase()}${part.substring(1).toLowerCase()}');
      } else if (part.length == 2 || RegExp(r'^\d{3}$').hasMatch(part)) {
        out.add(part.toUpperCase());
      } else {
        out.add(part.toLowerCase());
      }
    }
    return out.join('-');
  }

  /// The tag without `-u-` style extensions.
  static String base(String tag) {
    final parts = tag.split('-');
    final end = parts.indexWhere((part) => part.length == 1);
    if (end < 0) return tag;
    return parts.sublist(0, end).join('-');
  }

  static bool isSupported(String tag) {
    final language = base(tag).split('-').first.toLowerCase();
    return supported.contains(language);
  }

  /// The locale used for [requested]: itself when supported, else `en-US`.
  static String resolve(String? requested) {
    if (requested == null) return 'en-US';
    final tag = base(requested);
    if (isSupported(tag)) return tag;
    return 'en-US';
  }

  static String language(String tag) => tag.split('-').first.toLowerCase();

  static String region(String tag) {
    for (final part in tag.split('-').skip(1)) {
      if (part.length == 2 && RegExp(r'^[A-Za-z]{2}$').hasMatch(part)) {
        return part.toUpperCase();
      }
      if (part.length == 1) break;
    }
    return '';
  }
}
