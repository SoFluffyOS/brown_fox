/// Cutting CSS text into rules, and reading a rule's parts.
abstract final class CssText {
  /// The top-level rules of [text], each trimmed, comments left out.
  static List<String> splitRules(String text) {
    final rules = <String>[];
    var index = 0;
    while (index < text.length) {
      index = _skipSpace(text, index);
      if (index >= text.length) break;
      final end = _ruleEnd(text, index);
      final rule = _withoutComments(text.substring(index, end)).trim();
      if (rule.isNotEmpty) rules.add(rule);
      index = end;
    }
    return rules;
  }

  static int _skipSpace(String text, int from) {
    var index = from;
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C) {
        index++;
        continue;
      }
      if (unit == 0x2F &&
          index + 1 < text.length &&
          text.codeUnitAt(index + 1) == 0x2A) {
        final close = text.indexOf('*/', index + 2);
        index = switch (close < 0) {
          true => text.length,
          false => close + 2,
        };
        continue;
      }
      break;
    }
    return index;
  }

  /// Where the rule starting at [from] ends: after its closing brace, or
  /// after the `;` of a statement rule such as `@import`.
  static int _ruleEnd(String text, int from) {
    var depth = 0;
    var parens = 0;
    var index = from;
    while (index < text.length) {
      final char = text[index];
      switch (char) {
        case '"' || "'":
          index = _skipString(text, index);
          continue;
        case '/':
          if (index + 1 < text.length && text[index + 1] == '*') {
            final close = text.indexOf('*/', index + 2);
            index = switch (close < 0) {
              true => text.length,
              false => close + 2,
            };
            continue;
          }
        case '(':
          parens++;
        case ')':
          if (parens > 0) parens--;
        case '{':
          depth++;
        case '}':
          depth--;
          if (depth <= 0) return index + 1;
        case ';':
          if (depth == 0 && parens == 0) return index + 1;
      }
      index++;
    }
    return text.length;
  }

  static int _skipString(String text, int from) {
    final quote = text[from];
    var index = from + 1;
    while (index < text.length) {
      if (text[index] == '\\') {
        index += 2;
        continue;
      }
      if (text[index] == quote) return index + 1;
      index++;
    }
    return text.length;
  }

  static String _withoutComments(String text) =>
      text.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');

  /// The text before the first `{` and the text inside the outer braces,
  /// or the whole rule and `null` for a statement.
  static (String, String?) parts(String rule) {
    var index = 0;
    var parens = 0;
    while (index < rule.length) {
      final char = rule[index];
      if (char == '"' || char == "'") {
        index = _skipString(rule, index);
        continue;
      }
      if (char == '(') parens++;
      if (char == ')' && parens > 0) parens--;
      if (char == '{' && parens == 0) {
        final close = rule.lastIndexOf('}');
        final end = switch (close > index) {
          true => close,
          false => rule.length,
        };
        return (
          rule.substring(0, index).trim(),
          rule.substring(index + 1, end),
        );
      }
      index++;
    }
    var statement = rule.trim();
    if (statement.endsWith(';')) {
      statement = statement.substring(0, statement.length - 1);
    }
    return (statement.trim(), null);
  }
}
