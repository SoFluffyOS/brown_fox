/// The pieces of a rule's text as the CSS object model writes them back:
/// a style rule's declarations apart from the rules nested in it, selectors,
/// media queries and keyframe selectors in their serialized form.
abstract final class RuleText {
  /// The declarations of a style rule's [body] and the rules nested in it,
  /// each nested rule's text whole.
  static (String, List<String>) splitBody(String body) {
    if (!body.contains('{')) return (body, const []);
    final declarations = StringBuffer();
    final nested = <String>[];
    var start = 0;
    var index = 0;
    while (index < body.length) {
      final unit = body.codeUnitAt(index);
      switch (unit) {
        case 0x22 || 0x27:
          index = _pastString(body, index);
          continue;
        case 0x28:
          index = _pastParens(body, index);
          continue;
        case 0x3B:
          declarations.write(body.substring(start, index + 1));
          start = index + 1;
        case 0x7B when _isCustomProperty(body, start, index):
          index = _pastBlock(body, index);
          continue;
        case 0x7B:
          final end = _pastBlock(body, index);
          nested.add(body.substring(start, end).trim());
          start = end;
          index = end;
          continue;
      }
      index++;
    }
    declarations.write(body.substring(start));
    return (declarations.toString(), nested);
  }

  /// Whether the text from [start] to the brace at [brace] is the start of
  /// a custom property's value, the one declaration a block may stand in.
  static bool _isCustomProperty(String body, int start, int brace) {
    final head = body.substring(start, brace).trimLeft();
    return head.startsWith('--') && head.contains(':');
  }

  static int _pastString(String text, int from) {
    final quote = text.codeUnitAt(from);
    var index = from + 1;
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x5C) {
        index += 2;
        continue;
      }
      if (unit == quote) return index + 1;
      index++;
    }
    return text.length;
  }

  static int _pastParens(String text, int from) {
    var depth = 0;
    var index = from;
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x22 || unit == 0x27) {
        index = _pastString(text, index);
        continue;
      }
      if (unit == 0x28) depth++;
      if (unit == 0x29) {
        depth--;
        if (depth == 0) return index + 1;
      }
      index++;
    }
    return text.length;
  }

  static int _pastBlock(String text, int from) {
    var depth = 0;
    var index = from;
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x22 || unit == 0x27) {
        index = _pastString(text, index);
        continue;
      }
      if (unit == 0x7B) depth++;
      if (unit == 0x7D) {
        depth--;
        if (depth == 0) return index + 1;
      }
      index++;
    }
    return text.length;
  }

  /// Every `url()` of [text] with its address in double quotes.
  static String urls(String text) => text.replaceAllMapped(_url, (match) {
    final written = match[1] ?? match[2] ?? match[3] ?? '';
    final address = written.replaceAll('"', r'\"');
    return 'url("$address")';
  });

  static final RegExp _url = RegExp(
    r"""url\(\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|([^)\s]*))\s*\)""",
    caseSensitive: false,
  );

  /// An `@import` rule's prelude with its address as `url("...")`.
  static String import(String prelude) {
    final match = _importHead.firstMatch(prelude);
    if (match == null) return urls(prelude);
    final address = (match[2] ?? '').replaceAll('"', r'\"');
    return '@import url("$address")${prelude.substring(match.end)}';
  }

  static final RegExp _importHead = RegExp(
    r"""^@import\s*(["'])((?:(?!\1)[^\\]|\\.)*)\1""",
    caseSensitive: false,
  );

  /// A `unicode-range` value with its code points in their shortest hex.
  static String unicodeRange(String value) => value.replaceAllMapped(
    _codePoint,
    (match) =>
        (match[1] ?? '').replaceFirst(RegExp('^0+(?=.)'), '').toUpperCase(),
  );

  static final RegExp _codePoint = RegExp(r'(?<=[uU]\+|-)([0-9a-fA-F?]+)');

  /// [text] with every line after the first indented two spaces, for a rule
  /// written inside another.
  static String indent(String text) => text.replaceAll('\n', '\n  ');

  /// A media query list as Chrome writes it: one space after a feature's
  /// colon and none before.
  static String media(String prelude) =>
      prelude.replaceAllMapped(_feature, (match) => '(${match[1]}: ');

  static final RegExp _feature = RegExp(r'\(\s*([a-zA-Z-]+)\s*:\s*');

  /// A keyframe selector list with `from` and `to` as percentages.
  static String keyText(String text) => [
    for (final part in text.split(','))
      switch (part.trim().toLowerCase()) {
        'from' => '0%',
        'to' => '100%',
        final other => other,
      },
  ].join(', ');

  /// A selector list as Chrome serializes it: white space collapsed,
  /// combinators and commas spaced alike, type selectors in lower case,
  /// attribute values quoted, `An+B` written tight.
  static String selector(String text) {
    final out = StringBuffer();
    var index = 0;
    // Whether the next identifier starts a compound, where it is a type.
    var compoundStart = true;
    var pendingSpace = false;
    final nth = <bool>[];
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (_isSpace(unit)) {
        pendingSpace = true;
        index++;
        continue;
      }
      switch (unit) {
        case 0x3E || 0x2B || 0x7E when nth.isEmpty || !nth.last:
          // A combinator, the leading one of a relative selector included.
          if (out.isNotEmpty && !_endsOpen(out)) out.write(' ');
          out
            ..writeCharCode(unit)
            ..write(' ');
          pendingSpace = false;
          compoundStart = true;
          index++;
          continue;
        case 0x2C:
          out.write(', ');
          pendingSpace = false;
          compoundStart = true;
          index++;
          continue;
        case 0x29:
          if (nth.isNotEmpty) nth.removeLast();
          out.write(')');
          pendingSpace = false;
          compoundStart = false;
          index++;
          continue;
      }
      if (pendingSpace) {
        final inNth = nth.isNotEmpty && nth.last;
        final tight = inNth && (unit == 0x2B || unit == 0x2D || _endsSign(out));
        if (!tight && out.isNotEmpty && !_endsOpen(out)) {
          out.write(' ');
          compoundStart = !inNth;
        }
        pendingSpace = false;
      }
      switch (unit) {
        case 0x22 || 0x27:
          final end = _pastString(text, index);
          out.write(text.substring(index, end));
          index = end;
          compoundStart = false;
        case 0x5B:
          final end = _pastBracket(text, index);
          out.write(_attribute(text.substring(index + 1, end - 1)));
          index = end;
          compoundStart = false;
        case 0x3A:
          final start = index;
          index++;
          if (index < text.length && text.codeUnitAt(index) == 0x3A) index++;
          while (index < text.length && _isNameUnit(text.codeUnitAt(index))) {
            index++;
          }
          final name = text.substring(start, index).toLowerCase();
          out.write(name);
          if (index < text.length && text.codeUnitAt(index) == 0x28) {
            out.write('(');
            nth.add(name.startsWith(':nth-'));
            index++;
          }
          compoundStart = false;
        case 0x2A
            when index + 1 < text.length && text.codeUnitAt(index + 1) == 0x7C:
          // `*|` names any namespace, which with no default namespace is
          // written as nothing.
          index += 2;
        case 0x2E || 0x23:
          final start = index;
          index++;
          while (index < text.length && _isNameUnit(text.codeUnitAt(index))) {
            index++;
          }
          out.write(text.substring(start, index));
          compoundStart = false;
        default:
          final start = index;
          index++;
          while (index < text.length && _isNameUnit(text.codeUnitAt(index))) {
            index++;
          }
          final word = text.substring(start, index);
          final inNth = nth.isNotEmpty && nth.last;
          out.write(switch (compoundStart || inNth) {
            true => word.toLowerCase(),
            false => word,
          });
          compoundStart = false;
      }
    }
    return out.toString().trim();
  }

  static bool _endsOpen(StringBuffer out) {
    final text = out.toString();
    return text.endsWith('(') || text.endsWith(' ');
  }

  static bool _endsSign(StringBuffer out) {
    final text = out.toString();
    return text.endsWith('+') || text.endsWith('-');
  }

  static int _pastBracket(String text, int from) {
    var index = from + 1;
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x22 || unit == 0x27) {
        index = _pastString(text, index);
        continue;
      }
      if (unit == 0x5D) return index + 1;
      index++;
    }
    return text.length;
  }

  /// An attribute selector's inside, its value in double quotes.
  static String _attribute(String inside) {
    final match = _attributeParts.firstMatch(inside.trim());
    if (match == null) return '[${inside.trim()}]';
    final name = match[1] ?? '';
    final operator = match[2];
    if (operator == null) return '[$name]';
    var value = match[3] ?? '';
    if (value.length >= 2 &&
        (value.startsWith('"') || value.startsWith("'")) &&
        value.endsWith(value[0])) {
      value = value.substring(1, value.length - 1);
    }
    final flag = switch (match[4]) {
      final String given => ' ${given.toLowerCase()}',
      null => '',
    };
    final quoted = value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return '[$name$operator"$quoted"$flag]';
  }

  static final RegExp _attributeParts = RegExp(
    r'^([^\s~|^$*!=]+(?:\|[^\s~|^$*!=]+)?)\s*(?:([~|^$*]?=)\s*("(?:[^"\\]|\\.)*"|'
    r"'(?:[^'\\]|\\.)*'|[^\s]+)\s*([iIsS])?)?$",
  );

  static bool _isSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0D ||
      unit == 0x0C;

  static bool _isNameUnit(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x2D ||
      unit == 0x5F ||
      unit == 0x5C ||
      unit >= 0x80;
}
