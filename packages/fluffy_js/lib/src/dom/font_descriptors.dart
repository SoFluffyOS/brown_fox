import 'dart:math' as math;

/// The descriptors of a `FontFace`, in the order WebIDL reads a dictionary
/// (alphabetical), which decides which bad value an error names.
const fontDescriptorNames = [
  'ascentOverride',
  'descentOverride',
  'display',
  'featureSettings',
  'lineGapOverride',
  'sizeAdjust',
  'stretch',
  'style',
  'unicodeRange',
  'variant',
  'variationSettings',
  'weight',
];

/// What each descriptor reads before anything sets it.
const fontDescriptorDefaults = {
  'ascentOverride': 'normal',
  'descentOverride': 'normal',
  'display': 'auto',
  'featureSettings': 'normal',
  'lineGapOverride': 'normal',
  'sizeAdjust': '100%',
  'stretch': 'normal',
  'style': 'normal',
  'unicodeRange': 'U+0-10FFFF',
  'variant': 'normal',
  'variationSettings': 'normal',
  'weight': 'normal',
};

/// [text] as Chrome writes the descriptor [name] back, or `null` when it is
/// not a valid value for it.
String? normalizeFontDescriptor(String name, String text) {
  final value = text.trim();
  return switch (name) {
    'weight' => _weight(value),
    'style' => _style(value),
    'stretch' => _stretch(value),
    'unicodeRange' => _unicodeRange(value),
    'display' => _display(value),
    'featureSettings' => _featureSettings(value, variation: false),
    'variationSettings' => _featureSettings(value, variation: true),
    'variant' => _variant(value),
    'ascentOverride' ||
    'descentOverride' ||
    'lineGapOverride' => _percentage(value, allowNormal: true),
    'sizeAdjust' => _percentage(value, allowNormal: false),
    _ => null,
  };
}

final RegExp _number = RegExp(r'^[+-]?(?:\d+|\d*\.\d+)(?:[eE][+-]?\d+)?$');

List<String> _words(String value) => value.split(RegExp(r'\s+'));

/// A number as C's `%g` with six digits writes it, which is how Chrome
/// serializes the numbers of a descriptor.
String formatCssNumber(double value) {
  if (value == 0) return '0';
  final exponential = value.abs().toStringAsExponential(5);
  final marker = exponential.indexOf('e');
  final exponent = int.parse(exponential.substring(marker + 1));
  final sign = switch (value < 0) {
    true => '-',
    false => '',
  };
  String trim(String digits) {
    if (!digits.contains('.')) return digits;
    return digits.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  if (exponent < -4 || exponent >= 6) {
    final mantissa = trim(exponential.substring(0, marker));
    final magnitude = exponent.abs().toString().padLeft(2, '0');
    final exponentSign = switch (exponent < 0) {
      true => '-',
      false => '+',
    };
    return '$sign${mantissa}e$exponentSign$magnitude';
  }
  final places = math.max(0, 5 - exponent);
  return '$sign${trim(value.abs().toStringAsFixed(places))}';
}

String? _weight(String value) {
  final words = _words(value);
  if (words.length == 1) {
    final word = words.first.toLowerCase();
    if (word == 'normal' || word == 'bold') return word;
  }
  if (words.length > 2) return null;
  final numbers = <String>[];
  for (final word in words) {
    if (!_number.hasMatch(word)) return null;
    final parsed = double.parse(word);
    if (parsed < 1 || parsed > 1000) return null;
    numbers.add(formatCssNumber(parsed));
  }
  return numbers.join(' ');
}

final RegExp _angle = RegExp(
  r'^([+-]?(?:\d+|\d*\.\d+)(?:[eE][+-]?\d+)?)(deg|grad|rad|turn)$',
  caseSensitive: false,
);

String? _style(String value) {
  final words = _words(value.toLowerCase());
  final keyword = words.first;
  if (words.length == 1) {
    return switch (keyword) {
      'normal' || 'italic' || 'oblique' => keyword,
      _ => null,
    };
  }
  if (keyword != 'oblique' || words.length > 3) return null;
  final angles = <String>[];
  var isFlat = true;
  for (final word in words.skip(1)) {
    final match = _angle.firstMatch(word);
    if (match == null) return null;
    final amount = double.parse(match.group(1) ?? '');
    final unit = match.group(2) ?? 'deg';
    final degrees = switch (unit) {
      'rad' => amount * 180 / math.pi,
      'turn' => (amount * 360) % 360,
      'grad' => amount * 0.9,
      _ => amount,
    };
    // 100grad is 90deg, which Chrome's own conversion pushes past the end.
    final past = switch (unit) {
      'grad' => degrees.abs() >= 90,
      _ => degrees.abs() > 90,
    };
    if (past) return null;
    if (amount != 0) isFlat = false;
    angles.add('${formatCssNumber(amount)}$unit');
  }
  if (isFlat) return 'normal';
  return 'oblique ${angles.join(' ')}';
}

String? _stretch(String value) {
  final words = _words(value.toLowerCase());
  if (words.length == 1) {
    const keywords = {
      'normal',
      'ultra-condensed',
      'extra-condensed',
      'condensed',
      'semi-condensed',
      'semi-expanded',
      'expanded',
      'extra-expanded',
      'ultra-expanded',
    };
    if (keywords.contains(words.first)) return words.first;
  }
  if (words.length > 2) return null;
  final parts = <String>[];
  for (final word in words) {
    final amount = _percent(word);
    if (amount == null || amount < 0) return null;
    parts.add('${formatCssNumber(amount)}%');
  }
  return parts.join(' ');
}

/// The number of a `<percentage>` token, or `null`.
double? _percent(String word) {
  if (!word.endsWith('%')) return null;
  final digits = word.substring(0, word.length - 1);
  if (!_number.hasMatch(digits)) return null;
  return double.parse(digits);
}

String? _display(String value) {
  final word = value.toLowerCase();
  return switch (word) {
    'auto' || 'block' || 'swap' || 'fallback' || 'optional' => word,
    _ => null,
  };
}

String? _variant(String value) {
  final word = value.toLowerCase();
  return switch (word) {
    'normal' || 'small-caps' => word,
    _ => null,
  };
}

final RegExp _range = RegExp(
  r'^[uU]\+([0-9a-fA-F]{0,5}\?{0,6}|[0-9a-fA-F]{6})(?:-([0-9a-fA-F]{1,6}))?$',
);

String? _unicodeRange(String value) {
  const last = 0x10FFFF;
  final parts = <String>[];
  for (final piece in value.split(',')) {
    final match = _range.firstMatch(piece.trim());
    if (match == null) return null;
    final first = match.group(1) ?? '';
    final second = match.group(2);
    if (first.isEmpty || first.length > 6) return null;
    final int start;
    final int end;
    if (first.contains('?')) {
      if (second != null) return null;
      start = int.parse(first.replaceAll('?', '0'), radix: 16);
      end = int.parse(first.replaceAll('?', 'F'), radix: 16);
    } else {
      start = int.parse(first, radix: 16);
      end = switch (second) {
        final text? => int.parse(text, radix: 16),
        null => start,
      };
    }
    if (start > last || end > last || end < start) return null;
    final low = start.toRadixString(16).toUpperCase();
    final high = end.toRadixString(16).toUpperCase();
    parts.add(switch (start == end) {
      true => 'U+$low',
      false => 'U+$low-$high',
    });
  }
  return parts.join(', ');
}

/// A `font-feature-settings` or `font-variation-settings` list. Features
/// take an integer, `on` or `off`, and drop a value of 1; variations take a
/// number.
String? _featureSettings(String value, {required bool variation}) {
  if (value.toLowerCase() == 'normal') return 'normal';
  final entries = <String>[];
  for (final piece in _splitTopLevel(value)) {
    final match = RegExp(
      r'''^(["'])(.*)\1(?:\s+(\S+))?$''',
    ).firstMatch(piece.trim());
    if (match == null) return null;
    final tag = match.group(2) ?? '';
    final isTag =
        tag.length == 4 &&
        tag.codeUnits.every((unit) => unit >= 0x20 && unit <= 0x7E);
    if (!isTag) return null;
    final word = (match.group(3) ?? '').toLowerCase();
    final double amount;
    switch (word) {
      case '':
      case 'on':
        amount = 1;
      case 'off':
        amount = 0;
      default:
        final isInteger = RegExp(r'^[+-]?\d+$').hasMatch(word);
        final valid = switch (variation) {
          true => _number.hasMatch(word),
          false => isInteger,
        };
        if (!valid) return null;
        amount = double.parse(word);
    }
    final shows = variation || amount != 1;
    entries.add(switch (shows) {
      true => '"$tag" ${formatCssNumber(amount)}',
      false => '"$tag"',
    });
  }
  return entries.join(', ');
}

List<String> _splitTopLevel(String value) {
  final parts = <String>[];
  var start = 0;
  String? quote;
  for (var index = 0; index < value.length; index++) {
    final char = value[index];
    if (quote != null) {
      if (char == quote) quote = null;
      continue;
    }
    switch (char) {
      case '"' || "'":
        quote = char;
      case ',':
        parts.add(value.substring(start, index));
        start = index + 1;
    }
  }
  parts.add(value.substring(start));
  return parts;
}

/// `normal` or a non-negative percentage, or a `calc()` sum of them.
String? _percentage(String value, {required bool allowNormal}) {
  final lower = value.toLowerCase();
  if (allowNormal && lower == 'normal') return 'normal';
  final plain = _percent(lower);
  if (plain != null) {
    if (plain < 0) return null;
    return '${formatCssNumber(plain)}%';
  }
  final calc = RegExp(r'^calc\((.*)\)$').firstMatch(lower);
  if (calc == null) return null;
  var total = 0.0;
  var sign = 1.0;
  var expectTerm = true;
  for (final word in (calc.group(1) ?? '').trim().split(RegExp(r'\s+'))) {
    if (!expectTerm) {
      sign = switch (word) {
        '+' => 1,
        '-' => -1,
        _ => 0,
      };
      if (sign == 0) return null;
      expectTerm = true;
      continue;
    }
    final amount = _percent(word);
    if (amount == null) return null;
    total += sign * amount;
    expectTerm = false;
  }
  if (expectTerm || total < 0) return null;
  return 'calc(${formatCssNumber(total)}%)';
}

/// A family name as `FontFace.family` reads it back after the constructor:
/// a lone identifier stays, anything else becomes a quoted string.
String fontFamilyText(String name) {
  final isIdentifier = RegExp(
    r'^-?[A-Za-z_\u0080-\uFFFF][A-Za-z0-9_\-\u0080-\uFFFF]*$',
  ).hasMatch(name);
  const reserved = {
    'serif',
    'sans-serif',
    'cursive',
    'fantasy',
    'monospace',
    'system-ui',
    'math',
    'initial',
    'inherit',
    'unset',
    'default',
    'revert',
    'revert-layer',
  };
  if (isIdentifier && !reserved.contains(name.toLowerCase())) return name;
  final escaped = StringBuffer('"');
  for (final unit in name.codeUnits) {
    switch (unit) {
      case 0x22:
        escaped.write(r'\"');
      case 0x5C:
        escaped.write(r'\\');
      case < 0x20 || 0x7F:
        escaped.write('\\${unit.toRadixString(16)} ');
      default:
        escaped.writeCharCode(unit);
    }
  }
  return (escaped..write('"')).toString();
}

/// The family name a `FontFace.family` value stands for: the text of a
/// quoted string, or the identifier.
String fontFamilyName(String family) {
  final quoted = RegExp(r'^"(.*)"$', dotAll: true).firstMatch(family);
  final text = switch (quoted) {
    final match? => (match.group(1) ?? '').replaceAllMapped(
      RegExp(r'\\(?:([0-9a-fA-F]{1,6}) ?|(.))', dotAll: true),
      (escape) => switch (escape.group(1)) {
        final hex? => String.fromCharCode(int.parse(hex, radix: 16)),
        null => escape.group(2) ?? '',
      },
    ),
    null => family,
  };
  return text.trim();
}

/// The name a family goes by when faces are matched: [fontFamilyName] in
/// lower case.
String fontFamilyKey(String family) => fontFamilyName(family).toLowerCase();

/// One entry of a `src` list.
typedef FontSourceEntry = ({bool isLocal, String value, String format});

/// The entries of a `src` value, or `null` when it is not a list of
/// `url()` and `local()` entries with optional `format()` and `tech()`.
List<FontSourceEntry>? parseFontSourceList(String value) {
  final entry = RegExp(
    r'''^(?:url\(\s*(?:"([^"]*)"|'([^']*)'|([^\s"')]+))\s*\)|local\(\s*(?:"([^"]*)"|'([^']*)'|([^"')]+?))\s*\))(?:\s+format\(\s*(?:"([^"]*)"|'([^']*)'|([A-Za-z0-9-]+))\s*\))?(?:\s+tech\([^)]*\))?$''',
    caseSensitive: false,
  );
  final entries = <FontSourceEntry>[];
  for (final piece in _splitTopLevelParens(value)) {
    final match = entry.firstMatch(piece.trim());
    if (match == null) return null;
    String group(List<int> indexes) {
      for (final index in indexes) {
        if (match.group(index) case final text?) return text.trim();
      }
      return '';
    }

    final isLocal = piece.trim().toLowerCase().startsWith('local');
    entries.add((
      isLocal: isLocal,
      value: switch (isLocal) {
        true => group([4, 5, 6]),
        false => group([1, 2, 3]),
      },
      format: group([7, 8, 9]).toLowerCase(),
    ));
  }
  return entries;
}

List<String> _splitTopLevelParens(String value) {
  final parts = <String>[];
  var start = 0;
  var depth = 0;
  String? quote;
  for (var index = 0; index < value.length; index++) {
    final char = value[index];
    if (quote != null) {
      if (char == quote) quote = null;
      continue;
    }
    switch (char) {
      case '"' || "'":
        quote = char;
      case '(':
        depth++;
      case ')':
        depth--;
      case ',' when depth == 0:
        parts.add(value.substring(start, index));
        start = index + 1;
    }
  }
  parts.add(value.substring(start));
  return parts;
}
