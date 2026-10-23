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
/// decoded string value; numbers carry [number].
final class Token {
  const Token(
    this.type,
    this.text,
    this.start,
    this.end,
    this.line, {
    this.number = 0,
    this.bigInt,
    this.newlineBefore = false,
    this.template,
    this.flags = '',
  });

  final TokenType type;
  final String text;
  final int start;
  final int end;
  final int line;
  final num number;

  /// The value of a BigInt literal such as `10n`.
  final BigInt? bigInt;

  /// Whether a line break separates this token from the previous one, which
  /// drives automatic semicolon insertion.
  final bool newlineBefore;

  /// The parts of a template literal.
  final TemplateParts? template;

  /// Regex flags.
  final String flags;

  bool isPunct(String value) => type == TokenType.punctuator && text == value;

  bool isKeyword(String value) => type == TokenType.keyword && text == value;

  @override
  String toString() => '$type($text)';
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
