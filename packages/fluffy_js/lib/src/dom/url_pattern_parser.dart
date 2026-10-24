/// A pattern that could not be parsed.
final class PatternException implements Exception {
  const PatternException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum _Kind { char, escaped, open, close, regex, name, asterisk, modifier, end }

final class _Token {
  const _Token(this.kind, this.value);

  final _Kind kind;
  final String value;
}

/// How often a part of a pattern may repeat.
enum PartModifier { none, optional, zeroOrMore, oneOrMore }

/// One piece of a compiled component: literal text or a group.
final class PatternPart {
  PatternPart.fixed(this.value, this.modifier)
    : name = '',
      regex = '',
      prefix = '',
      suffix = '',
      isFixed = true;

  PatternPart.group({
    required this.name,
    required this.regex,
    required this.prefix,
    required this.suffix,
    required this.modifier,
  }) : value = '',
       isFixed = false;

  final bool isFixed;
  final String value;
  final String name;
  final String regex;
  final String prefix;
  final String suffix;
  final PartModifier modifier;
}

final RegExp _nameStart = RegExp(r'[\p{L}_$]', unicode: true);
final RegExp _nameBody = RegExp(r'[\p{L}\p{N}_$‌‍]', unicode: true);

List<_Token> _tokenize(String pattern) {
  final tokens = <_Token>[];
  var index = 0;
  while (index < pattern.length) {
    final char = pattern[index];
    switch (char) {
      case '*':
        tokens.add(const _Token(_Kind.asterisk, '*'));
        index++;
      case '+' || '?':
        tokens.add(_Token(_Kind.modifier, char));
        index++;
      case r'\':
        if (index + 1 >= pattern.length) {
          throw const PatternException('Invalid escape at end of pattern');
        }
        tokens.add(_Token(_Kind.escaped, pattern[index + 1]));
        index += 2;
      case '{':
        tokens.add(const _Token(_Kind.open, '{'));
        index++;
      case '}':
        tokens.add(const _Token(_Kind.close, '}'));
        index++;
      case ':':
        var end = index + 1;
        if (end < pattern.length && _nameStart.hasMatch(pattern[end])) {
          end++;
          while (end < pattern.length && _nameBody.hasMatch(pattern[end])) {
            end++;
          }
        }
        if (end == index + 1) {
          throw const PatternException('Missing parameter name');
        }
        tokens.add(_Token(_Kind.name, pattern.substring(index + 1, end)));
        index = end;
      case '(':
        var depth = 1;
        var end = index + 1;
        final buffer = StringBuffer();
        while (end < pattern.length && depth > 0) {
          final inner = pattern[end];
          if (inner == r'\') {
            if (end + 1 >= pattern.length) {
              throw const PatternException('Invalid escape in regex group');
            }
            buffer.write(inner + pattern[end + 1]);
            end += 2;
            continue;
          }
          if (inner == ')') {
            depth--;
            if (depth == 0) break;
          }
          if (inner == '(') {
            depth++;
            final isCapture =
                end + 1 >= pattern.length || pattern[end + 1] != '?';
            if (isCapture) {
              throw const PatternException('Nested capturing groups');
            }
          }
          buffer.write(inner);
          end++;
        }
        if (depth > 0) {
          throw const PatternException('Unbalanced regex group');
        }
        final body = buffer.toString();
        if (body.isEmpty || body.startsWith('?')) {
          throw const PatternException('Invalid regex group');
        }
        tokens.add(_Token(_Kind.regex, body));
        index = end + 1;
      default:
        tokens.add(_Token(_Kind.char, char));
        index++;
    }
  }
  tokens.add(const _Token(_Kind.end, ''));
  return tokens;
}

/// Parses a component pattern into parts. [prefixCodePoint] is the character
/// a modifier takes along with a group (`/` in paths), and [segmentRegex] the
/// default expression of `:name`.
List<PatternPart> parsePattern(
  String pattern, {
  required String prefixCodePoint,
  required String segmentRegex,
  String Function(String text)? canonicalize,
}) {
  final tokens = _tokenize(pattern);
  final parts = <PatternPart>[];
  var position = 0;
  var unnamed = 0;
  var pending = StringBuffer();

  _Token peek() => tokens[position];
  _Token? take(_Kind kind) {
    if (tokens[position].kind != kind) return null;
    return tokens[position++];
  }

  String fixedText(String text) => switch (canonicalize) {
    final transform? => transform(text),
    null => text,
  };

  void flush() {
    if (pending.isEmpty) return;
    parts.add(
      PatternPart.fixed(fixedText(pending.toString()), PartModifier.none),
    );
    pending = StringBuffer();
  }

  PartModifier modifier() {
    final token = peek();
    if (token.kind == _Kind.modifier) {
      position++;
      return switch (token.value) {
        '?' => PartModifier.optional,
        _ => PartModifier.oneOrMore,
      };
    }
    if (token.kind == _Kind.asterisk) {
      position++;
      return PartModifier.zeroOrMore;
    }
    return PartModifier.none;
  }

  String consumeText() {
    final buffer = StringBuffer();
    while (true) {
      final token = peek();
      if (token.kind == _Kind.char || token.kind == _Kind.escaped) {
        buffer.write(token.value);
        position++;
        continue;
      }
      return buffer.toString();
    }
  }

  PatternPart? group(String prefix, String suffix) {
    final nameToken = take(_Kind.name);
    final regexToken = take(_Kind.regex);
    _Token? asterisk;
    if (nameToken == null && regexToken == null) {
      asterisk = take(_Kind.asterisk);
    }
    if (nameToken == null && regexToken == null && asterisk == null) {
      return null;
    }
    final name = switch (nameToken) {
      final named? => named.value,
      null => '${unnamed++}',
    };
    final regex = switch ((regexToken, asterisk)) {
      (final custom?, _) => custom.value,
      (_, _?) => '.*',
      _ => segmentRegex,
    };
    return PatternPart.group(
      name: name,
      regex: regex,
      prefix: fixedText(prefix),
      suffix: fixedText(suffix),
      modifier: PartModifier.none,
    );
  }

  PatternPart withModifier(PatternPart part, PartModifier next) =>
      PatternPart.group(
        name: part.name,
        regex: part.regex,
        prefix: part.prefix,
        suffix: part.suffix,
        modifier: next,
      );

  while (peek().kind != _Kind.end) {
    final leading = take(_Kind.char);
    final startsGroup =
        peek().kind == _Kind.name ||
        peek().kind == _Kind.regex ||
        peek().kind == _Kind.asterisk;
    if (startsGroup) {
      var prefix = leading?.value ?? '';
      if (prefix.isNotEmpty && prefix != prefixCodePoint) {
        pending.write(prefix);
        prefix = '';
      }
      flush();
      final part = group(prefix, '');
      if (part == null) continue;
      parts.add(withModifier(part, modifier()));
      continue;
    }
    if (leading != null) {
      pending.write(leading.value);
      continue;
    }
    final escaped = take(_Kind.escaped);
    if (escaped != null) {
      pending.write(escaped.value);
      continue;
    }
    if (take(_Kind.open) != null) {
      final prefix = consumeText();
      final part = group(prefix, '');
      final suffix = consumeText();
      if (take(_Kind.close) == null) {
        throw const PatternException('Missing closing brace');
      }
      final next = modifier();
      flush();
      if (part == null) {
        // `{text}?`: a literal group with a modifier.
        if (prefix.isEmpty && suffix.isEmpty) continue;
        parts.add(PatternPart.fixed(fixedText('$prefix$suffix'), next));
        continue;
      }
      parts.add(
        PatternPart.group(
          name: part.name,
          regex: part.regex,
          prefix: fixedText(prefix),
          suffix: fixedText(suffix),
          modifier: next,
        ),
      );
      continue;
    }
    throw PatternException('Unexpected token ${peek().value}');
  }
  flush();
  return parts;
}

String _escapeRegex(String text) =>
    text.replaceAllMapped(RegExp(r'[.+*?^${}()|\[\]\\/-]'), (m) => '\\${m[0]}');

String _modifierSuffix(PartModifier modifier) => switch (modifier) {
  PartModifier.none => '',
  PartModifier.optional => '?',
  PartModifier.zeroOrMore => '*',
  PartModifier.oneOrMore => '+',
};

/// The regular expression source for [parts] and the names of its groups,
/// in order.
({String source, List<String> names, bool hasRegexGroups}) generateRegex(
  List<PatternPart> parts,
  String segmentRegex,
) {
  final out = StringBuffer('^');
  final names = <String>[];
  var hasRegexGroups = false;
  for (final part in parts) {
    if (part.isFixed) {
      final text = _escapeRegex(part.value);
      switch (part.modifier) {
        case PartModifier.none:
          out.write(text);
        default:
          out.write('(?:$text)${_modifierSuffix(part.modifier)}');
      }
      continue;
    }
    if (part.regex != segmentRegex && part.regex != '.*') {
      hasRegexGroups = true;
    }
    names.add(part.name);
    final prefix = _escapeRegex(part.prefix);
    final suffix = _escapeRegex(part.suffix);
    final repeats =
        part.modifier == PartModifier.zeroOrMore ||
        part.modifier == PartModifier.oneOrMore;
    if (part.prefix.isEmpty && part.suffix.isEmpty) {
      switch (repeats) {
        case false:
          out.write('(${part.regex})${_modifierSuffix(part.modifier)}');
        case true:
          out.write('((?:${part.regex})${_modifierSuffix(part.modifier)})');
      }
      continue;
    }
    switch (repeats) {
      case false:
        out.write(
          '(?:$prefix(${part.regex})$suffix)${_modifierSuffix(part.modifier)}',
        );
      case true:
        final optional = switch (part.modifier) {
          PartModifier.zeroOrMore => '?',
          _ => '',
        };
        out.write(
          '(?:$prefix((?:${part.regex})(?:$suffix$prefix(?:${part.regex}))*)$suffix)$optional',
        );
    }
  }
  out.write(r'$');
  return (source: out.toString(), names: names, hasRegexGroups: hasRegexGroups);
}

/// The pattern text for [parts], as `URLPattern`'s properties report it.
String patternString(
  List<PatternPart> parts,
  String segmentRegex,
  String prefixCodePoint,
) {
  final out = StringBuffer();
  for (final part in parts) {
    if (part.isFixed) {
      final text = part.value.replaceAllMapped(
        RegExp(r'[+*?:{}()\\]'),
        (m) => '\\${m[0]}',
      );
      switch (part.modifier) {
        case PartModifier.none:
          out.write(text);
        default:
          out.write('{$text}${_modifierSuffix(part.modifier)}');
      }
      continue;
    }
    final isNumbered = int.tryParse(part.name) != null;
    final isDefault = part.regex == segmentRegex;
    final body = switch ((isNumbered, part.regex)) {
      (true, '.*') => '*',
      (true, final regex) => '($regex)',
      (false, _) when isDefault => ':${part.name}',
      (false, final regex) => ':${part.name}($regex)',
    };
    final needsBraces =
        part.suffix.isNotEmpty ||
        (part.prefix.isNotEmpty && part.prefix != prefixCodePoint);
    switch (needsBraces) {
      case true:
        out.write(
          '{${part.prefix}$body${part.suffix}}${_modifierSuffix(part.modifier)}',
        );
      case false:
        out.write(
          '${part.prefix}$body${_modifierSuffix(part.modifier)}',
        );
    }
  }
  return out.toString();
}
