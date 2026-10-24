import 'dart:math' as math;

/// String ordering the way ICU's root collation does it for Latin text:
/// spaces and punctuation, then digits, then letters; accents break ties
/// after letters, and case after accents, with lowercase first.
final class Collation {
  Collation({
    required this.language,
    this.numeric = false,
    this.caseFirst = 'false',
    this.sensitivity = 'variant',
    this.ignorePunctuation = false,
  });

  final String language;
  final bool numeric;

  /// `false`, `upper` or `lower`.
  final String caseFirst;

  /// `base`, `accent`, `case` or `variant`.
  final String sensitivity;
  final bool ignorePunctuation;

  static const _whitespace = '\t\n\u000B\u000C\r         　';
  static const _symbols = '_-,;:!?.\'"()[]{}@*/\\&#%`^+<=>|~\$';
  static const _digitMarker = 2000100;

  /// Accented Latin letters as `base` plus an accent number, written as
  /// `accented base accent` triples in one string for compactness.
  static final Map<int, (String, int)> _accents = _buildAccents();

  static Map<int, (String, int)> _buildAccents() {
    // accent numbers: 1 acute 2 grave 3 breve 4 circumflex 5 caron 6 ring
    // 7 diaeresis 8 double acute 9 tilde 10 dot 11 cedilla 12 ogonek
    // 13 macron 14 stroke
    const groups = <String, List<String>>{
      'a': [
        'á1',
        'à2',
        'ă3',
        'â4',
        'ǎ5',
        'å6',
        'ä7',
        'ã9',
        'ȧ10',
        'ą12',
        'ā13',
      ],
      'c': ['ć1', 'ĉ4', 'č5', 'ċ10', 'ç11'],
      'd': ['ď5', 'đ14'],
      'e': ['é1', 'è2', 'ĕ3', 'ê4', 'ě5', 'ë7', 'ė10', 'ę12', 'ē13'],
      'g': ['ǵ1', 'ğ3', 'ĝ4', 'ǧ5', 'ġ10', 'ģ11'],
      'h': ['ĥ4', 'ħ14'],
      'i': ['í1', 'ì2', 'ĭ3', 'î4', 'ǐ5', 'ï7', 'ĩ9', 'į12', 'ī13'],
      'j': ['ĵ4'],
      'k': ['ķ11', 'ǩ5'],
      'l': ['ĺ1', 'ľ5', 'ļ11', 'ł14'],
      'n': ['ń1', 'ǹ2', 'ň5', 'ñ9', 'ņ11'],
      'o': [
        'ó1',
        'ò2',
        'ŏ3',
        'ô4',
        'ǒ5',
        'ö7',
        'ő8',
        'õ9',
        'ȯ10',
        'ǫ12',
        'ō13',
        'ø14',
      ],
      'r': ['ŕ1', 'ř5', 'ŗ11'],
      's': ['ś1', 'ŝ4', 'š5', 'ş11'],
      't': ['ť5', 'ţ11', 'ŧ14'],
      'u': ['ú1', 'ù2', 'ŭ3', 'û4', 'ǔ5', 'ů6', 'ü7', 'ű8', 'ũ9', 'ų12', 'ū13'],
      'w': ['ŵ4'],
      'y': ['ý1', 'ŷ4', 'ÿ7'],
      'z': ['ź1', 'ž5', 'ż10'],
    };
    final map = <int, (String, int)>{};
    groups.forEach((base, forms) {
      for (final form in forms) {
        final accent = int.parse(form.substring(1));
        final lower = form.substring(0, 1);
        map[lower.runes.first] = (base, accent);
        map[lower.toUpperCase().runes.first] = (base.toUpperCase(), accent);
      }
    });
    return map;
  }

  /// Order of letters after `z` that some languages give their own place.
  static const _afterZ = {
    'sv': 'åäö',
    'fi': 'åäö',
    'da': 'æøå',
    'nb': 'æøå',
    'no': 'æøå',
    'nn': 'æøå',
  };

  /// Compares [a] and [b]: negative, zero or positive.
  int compare(String a, String b) {
    final left = _key(a);
    final right = _key(b);
    var order = _lists(left.primary, right.primary);
    if (order != 0) return order;
    if (sensitivity == 'variant' || sensitivity == 'accent') {
      order = _lists(left.secondary, right.secondary);
      if (order != 0) return order;
    }
    if (sensitivity == 'variant' || sensitivity == 'case') {
      order = _lists(left.tertiary, right.tertiary);
      if (order != 0) return order;
    }
    return 0;
  }

  static int _lists(List<int> a, List<int> b) {
    final shared = math.min(a.length, b.length);
    for (var index = 0; index < shared; index++) {
      if (a[index] != b[index]) return a[index].compareTo(b[index]).sign;
    }
    return a.length.compareTo(b.length).sign;
  }

  ({List<int> primary, List<int> secondary, List<int> tertiary}) _key(
    String text,
  ) {
    final primary = <int>[];
    final secondary = <int>[];
    final tertiary = <int>[];
    final runes = text.runes.toList();
    final upperFirst = caseFirst == 'upper';

    void add(int p, int s, bool upper) {
      primary.add(p);
      secondary.add(s);
      tertiary.add(switch (upper != upperFirst) {
        true => 1,
        false => 0,
      });
    }

    final tailor = _afterZ[language];
    var index = 0;
    while (index < runes.length) {
      final rune = runes[index];
      final char = String.fromCharCode(rune);
      // Digits, as a number when asked.
      if (rune >= 0x30 && rune <= 0x39) {
        if (numeric) {
          var end = index;
          while (end < runes.length &&
              runes[end] >= 0x30 &&
              runes[end] <= 0x39) {
            end++;
          }
          var digits = runes
              .sublist(index, end)
              .map(String.fromCharCode)
              .join();
          digits = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
          primary
            ..add(_digitMarker)
            ..add(digits.length);
          secondary
            ..add(0)
            ..add(0);
          tertiary
            ..add(0)
            ..add(0);
          for (final unit in digits.codeUnits) {
            primary.add(unit - 0x30);
            secondary.add(0);
            tertiary.add(0);
          }
          index = end;
          continue;
        }
        add(2000000 + rune - 0x30, 0, false);
        index++;
        continue;
      }
      final whitespace = _whitespace.indexOf(char);
      if (whitespace >= 0) {
        index++;
        if (!ignorePunctuation) add(1 + whitespace, 0, false);
        continue;
      }
      final symbol = _symbols.indexOf(char);
      if (symbol >= 0) {
        index++;
        if (!ignorePunctuation) add(100 + symbol, 0, false);
        continue;
      }
      final lower = char.toLowerCase();
      final isUpper = lower != char;
      if (tailor != null) {
        final extra = tailor.indexOf(lower);
        if (extra >= 0 && lower.length == 1) {
          add(3000000 + 2700 + extra, 0, isUpper);
          index++;
          continue;
        }
      }
      if (language == 'es' && (lower == 'ñ')) {
        add(3000000 + 13 * 100 + 50, 0, isUpper);
        index++;
        continue;
      }
      final accented = _accents[rune];
      if (accented != null) {
        final base = accented.$1.toLowerCase().codeUnitAt(0) - 0x61;
        add(
          3000000 + base * 100,
          accented.$2,
          accented.$1 != accented.$1.toLowerCase(),
        );
        index++;
        continue;
      }
      if (rune >= 0x61 && rune <= 0x7A || rune >= 0x41 && rune <= 0x5A) {
        add(3000000 + (lower.codeUnitAt(0) - 0x61) * 100, 0, isUpper);
        index++;
        continue;
      }
      switch (lower) {
        case 'ß':
          add(3000000 + 18 * 100, 0, false);
          add(3000000 + 18 * 100, 15, false);
        case 'æ':
          add(3000000, 16, isUpper);
          add(3000000 + 4 * 100, 16, isUpper);
        case 'œ':
          add(3000000 + 14 * 100, 17, isUpper);
          add(3000000 + 4 * 100, 17, isUpper);
        case 'ð':
          add(3000000 + 3 * 100, 18, isUpper);
        case 'þ':
          add(3000000 + 2650, 0, isUpper);
        case 'ı':
          add(3000000 + 8 * 100, 19, false);
        default:
          final isLetterLike = RegExp(
            r'\p{L}|\p{N}|\p{M}',
            unicode: true,
          ).hasMatch(char);
          if (isLetterLike) {
            add(4000000 + lower.runes.first, 0, isUpper);
          } else if (!ignorePunctuation) {
            add(1000 + rune, 0, false);
          }
      }
      index++;
    }
    return (primary: primary, secondary: secondary, tertiary: tertiary);
  }
}
