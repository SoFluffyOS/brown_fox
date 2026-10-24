enum TokenType {
  number,
  bigint,
  string,
  template,
  identifier,
  keyword,
  punctuator,
  regex,
  eof,
}

/// One lexical token. [text] is the identifier, keyword, punctuator or the
/// decoded string value. Keywords and punctuators carry the canonical string
/// the lexer owns, so [isPunct] and [isKeyword] compare by identity.
class Token {
  const Token(
    this.type,
    this.text,
    this.start,
    this.end,
    this.line,
    this.newlineBefore,
  );

  final TokenType type;
  final String text;
  final int start;
  final int end;
  final int line;

  /// Whether a line break separates this token from the previous one, which
  /// drives automatic semicolon insertion.
  final bool newlineBefore;

  /// The value of a numeric literal.
  num get number => 0;

  /// The value of a BigInt literal such as `10n`.
  BigInt? get bigInt => null;

  /// The parts of a template literal.
  TemplateParts? get template => null;

  /// Regex flags.
  String get flags => '';

  bool isPunct(String value) =>
      type == TokenType.punctuator && identical(text, value);

  bool isKeyword(String value) =>
      type == TokenType.keyword && identical(text, value);

  @override
  String toString() => '$type($text)';
}

/// A numeric literal; its text is left empty because only the value is used.
final class NumberToken extends Token {
  const NumberToken(
    int start,
    int end,
    int line,
    bool newlineBefore,
    this.value,
  ) : super(TokenType.number, '', start, end, line, newlineBefore);

  final num value;

  @override
  num get number => value;

  @override
  String toString() => 'TokenType.number($value)';
}

final class BigIntToken extends Token {
  const BigIntToken(
    String text,
    int start,
    int end,
    int line,
    bool newlineBefore,
    this.value,
  ) : super(TokenType.bigint, text, start, end, line, newlineBefore);

  final BigInt value;

  @override
  BigInt? get bigInt => value;
}

final class TemplateToken extends Token {
  const TemplateToken(
    int start,
    int end,
    int line,
    bool newlineBefore,
    this.parts,
  ) : super(TokenType.template, '', start, end, line, newlineBefore);

  final TemplateParts parts;

  @override
  TemplateParts? get template => parts;
}

final class RegexToken extends Token {
  const RegexToken(
    String pattern,
    int start,
    int end,
    int line,
    bool newlineBefore,
    this.regexFlags,
  ) : super(TokenType.regex, pattern, start, end, line, newlineBefore);

  final String regexFlags;

  @override
  String get flags => regexFlags;
}

/// A template literal split into its string pieces and the token lists of
/// its `${}` expressions.
final class TemplateParts {
  const TemplateParts(this.strings, this.raws, this.expressions);

  final List<String> strings;
  final List<String> raws;
  final List<List<Token>> expressions;
}

/// A syntax error with its position.
final class JsSyntaxError implements Exception {
  JsSyntaxError(this.message, this.line, {this.offset = -1});

  final String message;
  final int line;

  /// Character offset of the problem in the source, or -1 when unknown.
  final int offset;

  @override
  String toString() => 'SyntaxError: $message (line $line)';
}
