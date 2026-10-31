/// A CSS `font` shorthand as `document.fonts.check` and `load` read it: what
/// they need of it is the weight, the style and the family names.
final class FontQuery {
  const FontQuery(this.families, this.weight, this.italic);

  /// The lower-case names of the families, in order; empty for a system font
  /// keyword such as `caption`.
  final List<String> families;
  final double weight;
  final bool italic;

  static const _systemFonts = {
    'caption',
    'icon',
    'menu',
    'message-box',
    'small-caption',
    'status-bar',
  };

  static const _sizeKeywords = {
    'xx-small',
    'x-small',
    'small',
    'medium',
    'large',
    'x-large',
    'xx-large',
    'xxx-large',
    'larger',
    'smaller',
  };

  static const _stretchKeywords = {
    'ultra-condensed',
    'extra-condensed',
    'condensed',
    'semi-condensed',
    'semi-expanded',
    'expanded',
    'extra-expanded',
    'ultra-expanded',
  };

  static const _reserved = {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
    'default',
  };

  static final RegExp _number = RegExp(
    r'^[+-]?(?:\d+|\d*\.\d+)(?:[eE][+-]?\d+)?$',
  );

  static final RegExp _length = RegExp(
    r'^[+]?(?:\d+|\d*\.\d+)(?:[eE][+-]?\d+)?(?:px|em|rem|ex|rex|ch|rch|cap|rcap|ic|ric|lh|rlh|cm|mm|q|in|pt|pc|vw|vh|vi|vb|vmin|vmax|svw|svh|lvw|lvh|dvw|dvh|%)$',
  );

  static final RegExp _angle = RegExp(
    r'^[+-]?(?:\d+|\d*\.\d+)(?:[eE][+-]?\d+)?(?:deg|grad|rad|turn)$',
  );

  /// The query [text] stands for, or `null` when it is not a `font` value.
  static FontQuery? parse(String text) {
    final source = text.trim();
    if (source.isEmpty) return null;
    if (_systemFonts.contains(source.toLowerCase())) {
      return const FontQuery([], 400, false);
    }
    final tokens = _tokens(source);
    var weight = 400.0;
    var italic = false;
    var sawStyle = false;
    var sawVariant = false;
    var sawWeight = false;
    var sawStretch = false;
    var index = 0;
    while (index < tokens.length) {
      final token = tokens[index];
      final word = token.text.toLowerCase();
      if (word == 'normal') {
        index++;
        continue;
      }
      if (word == 'italic' || word == 'oblique') {
        if (sawStyle) return null;
        sawStyle = true;
        italic = true;
        index++;
        if (word == 'oblique' &&
            index < tokens.length &&
            _angle.hasMatch(tokens[index].text.toLowerCase())) {
          index++;
        }
        continue;
      }
      if (word == 'small-caps') {
        if (sawVariant) return null;
        sawVariant = true;
        index++;
        continue;
      }
      final amount = switch (word) {
        'bold' || 'bolder' => 700.0,
        'lighter' => 300.0,
        _ when _number.hasMatch(word) => switch (double.parse(word)) {
          final value when value >= 1 && value <= 1000 => value,
          _ => null,
        },
        _ => null,
      };
      if (amount != null) {
        if (sawWeight) return null;
        sawWeight = true;
        weight = amount;
        index++;
        continue;
      }
      if (_stretchKeywords.contains(word)) {
        if (sawStretch) return null;
        sawStretch = true;
        index++;
        continue;
      }
      break;
    }
    if (index >= tokens.length) return null;
    final size = tokens[index];
    final slash = size.text.indexOf('/');
    final sizeText = switch (slash) {
      < 0 => size.text,
      _ => size.text.substring(0, slash),
    };
    if (!_isSize(sizeText.toLowerCase())) return null;
    var next = index + 1;
    var lineHeight = switch (slash) {
      < 0 => null,
      _ => size.text.substring(slash + 1),
    };
    if (lineHeight == null &&
        next < tokens.length &&
        tokens[next].text.startsWith('/')) {
      lineHeight = tokens[next].text.substring(1);
      next++;
    }
    if (lineHeight != null) {
      if (lineHeight.isEmpty) {
        if (next >= tokens.length) return null;
        lineHeight = tokens[next].text;
        next++;
      }
      if (!_isLineHeight(lineHeight.toLowerCase())) return null;
    }
    if (next >= tokens.length) return null;
    final families = _families(source.substring(tokens[next].start));
    if (families == null) return null;
    return FontQuery(families, weight, italic);
  }

  static bool _isSize(String word) {
    if (_sizeKeywords.contains(word)) return true;
    if (word == '0') return true;
    if (_length.hasMatch(word)) return true;
    return _isCalc(word);
  }

  static bool _isLineHeight(String word) {
    if (word == 'normal') return true;
    if (_number.hasMatch(word)) return !word.startsWith('-');
    if (_length.hasMatch(word)) return true;
    return _isCalc(word);
  }

  /// A math function holding at least one length or percentage.
  static bool _isCalc(String word) {
    final isFunction = RegExp(r'^(?:calc|min|max|clamp)\(.*\)$').hasMatch(word);
    if (!isFunction) return false;
    return RegExp(
      r'\d(?:px|em|rem|ex|ch|cm|mm|q|in|pt|pc|vw|vh|vmin|vmax|%)',
    ).hasMatch(word);
  }

  /// Words split at white space outside parentheses and strings, each with
  /// where it starts.
  static List<({String text, int start})> _tokens(String source) {
    final tokens = <({String text, int start})>[];
    var start = -1;
    var depth = 0;
    String? quote;
    for (var index = 0; index <= source.length; index++) {
      final char = switch (index < source.length) {
        true => source[index],
        false => ' ',
      };
      final isSpace = char == ' ' || char == '\t' || char == '\n';
      if (start < 0) {
        if (isSpace) continue;
        start = index;
      }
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
      }
      if (isSpace && depth <= 0) {
        tokens.add((text: source.substring(start, index), start: start));
        start = -1;
        depth = 0;
      }
    }
    if (start >= 0) {
      tokens.add((text: source.substring(start), start: start));
    }
    return tokens;
  }

  /// The family names of a list: strings, or runs of identifiers.
  static List<String>? _families(String list) {
    final names = <String>[];
    var index = 0;
    while (true) {
      while (index < list.length && ' \t\n'.contains(list[index])) {
        index++;
      }
      if (index >= list.length) return null;
      final first = list[index];
      if (first == '"' || first == "'") {
        final buffer = StringBuffer();
        index++;
        while (index < list.length && list[index] != first) {
          if (list[index] == r'\' && index + 1 < list.length) index++;
          buffer.write(list[index]);
          index++;
        }
        index++;
        names.add(buffer.toString().trim().toLowerCase());
      } else {
        final words = <String>[];
        while (index < list.length && list[index] != ',') {
          if (' \t\n'.contains(list[index])) {
            index++;
            continue;
          }
          final start = index;
          while (index < list.length && !' \t\n,'.contains(list[index])) {
            if (list[index] == r'\' && index + 1 < list.length) index++;
            index++;
          }
          words.add(list.substring(start, index));
        }
        if (words.isEmpty) return null;
        for (final word in words) {
          if (!_isIdentifier(word)) return null;
          if (_reserved.contains(word.toLowerCase())) return null;
        }
        names.add(words.map(_unescape).join(' ').toLowerCase());
      }
      while (index < list.length && ' \t\n'.contains(list[index])) {
        index++;
      }
      if (index >= list.length) return names;
      if (list[index] != ',') return null;
      index++;
    }
  }

  static String _unescape(String word) =>
      word.replaceAllMapped(RegExp(r'\\(.)', dotAll: true), (m) => m[1] ?? '');

  static final RegExp _identifier = RegExp(
    r'^(?:--|-?(?:[A-Za-z_\u0080-\uFFFF]|\\.))(?:[A-Za-z0-9_\-\u0080-\uFFFF]|\\.)*$',
    dotAll: true,
  );

  static bool _isIdentifier(String word) => _identifier.hasMatch(word);
}
