import 'package:fluffy_js/src/lexer/token.dart';

const Set<String> _keywords = {
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'debugger',
  'default',
  'delete',
  'do',
  'else',
  'export',
  'extends',
  'finally',
  'for',
  'function',
  'if',
  'import',
  'in',
  'instanceof',
  'new',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'try',
  'typeof',
  'var',
  'void',
  'while',
  'with',
  'null',
  'true',
  'false',
};

/// The punctuators by their first character, in the order they are tried, so
/// a token is tested against the few that could start it.
final Map<int, List<String>> _punctuatorsByFirst = () {
  final grouped = <int, List<String>>{};
  for (final candidate in _punctuators) {
    (grouped[candidate.codeUnitAt(0)] ??= []).add(candidate);
  }
  return grouped;
}();

const List<String> _punctuators = [
  '>>>=',
  '...',
  '===',
  '!==',
  '**=',
  '<<=',
  '>>=',
  '>>>',
  '&&=',
  '||=',
  '??=',
  '=>',
  '==',
  '!=',
  '<=',
  '>=',
  '&&',
  '||',
  '??',
  '?.',
  '++',
  '--',
  '+=',
  '-=',
  '*=',
  '/=',
  '%=',
  '&=',
  '|=',
  '^=',
  '<<',
  '>>',
  '**',
  '{',
  '}',
  '(',
  ')',
  '[',
  ']',
  ';',
  ',',
  '<',
  '>',
  '+',
  '-',
  '*',
  '/',
  '%',
  '&',
  '|',
  '^',
  '!',
  '~',
  '?',
  ':',
  '=',
  '.',
  '@',
  '#',
];

/// Turns source text into tokens, deciding between division and regex
/// literals from the previous token.
final class Lexer {
  Lexer(this._source, {int line = 1}) : _line = line;

  final String _source;
  var _index = 0;
  var _line = 1;
  var _newline = false;
  final List<bool> _parenHeads = [];
  var _closedHead = false;

  /// Tokenizes the whole source, ending with an `eof` token.
  List<Token> tokenize() {
    final tokens = <Token>[];
    while (true) {
      final token = _next(tokens.isEmpty ? null : tokens.last);
      tokens.add(token);
      if (token.type == TokenType.eof) return tokens;
    }
  }

  Token _next(Token? previous) {
    _skipTrivia();
    final start = _index;
    final newline = _newline;
    _newline = false;
    if (_index >= _source.length) {
      return Token(
        TokenType.eof,
        '',
        start,
        start,
        _line,
        newlineBefore: newline,
      );
    }
    final unit = _source.codeUnitAt(_index);
    if (_isIdentStart(unit)) return _identifier(start, newline);
    if (_isDigit(unit) || (unit == 0x2E && _isDigit(_peek(1)))) {
      return _numberToken(start, newline);
    }
    if (unit == 0x22 || unit == 0x27) return _stringToken(start, newline, unit);
    if (unit == 0x60) return _templateToken(start, newline);
    if (unit == 0x2F && _regexAllowed(previous)) {
      final regex = _regexToken(start, newline);
      if (regex != null) return regex;
    }
    return _punctuator(start, newline, previous);
  }

  int _peek(int offset) {
    final position = _index + offset;
    if (position >= _source.length) return 0;
    return _source.codeUnitAt(position);
  }

  void _skipTrivia() {
    while (_index < _source.length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == 0x0A) {
        _line++;
        _newline = true;
        _index++;
        continue;
      }
      if (unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0D ||
          unit == 0x0B ||
          unit == 0x0C ||
          unit == 0xA0 ||
          unit == 0xFEFF ||
          unit == 0x2028 ||
          unit == 0x2029) {
        if (unit == 0x2028 || unit == 0x2029) _newline = true;
        _index++;
        continue;
      }
      if (unit == 0x2F && _peek(1) == 0x2F) {
        while (_index < _source.length && _source.codeUnitAt(_index) != 0x0A) {
          _index++;
        }
        continue;
      }
      if (unit == 0x2F && _peek(1) == 0x2A) {
        _index += 2;
        while (_index < _source.length &&
            !(_source.codeUnitAt(_index) == 0x2A && _peek(1) == 0x2F)) {
          if (_source.codeUnitAt(_index) == 0x0A) {
            _line++;
            _newline = true;
          }
          _index++;
        }
        _index = _index + 2;
        continue;
      }
      if (unit == 0x23 && _index == 0 && _peek(1) == 0x21) {
        while (_index < _source.length && _source.codeUnitAt(_index) != 0x0A) {
          _index++;
        }
        continue;
      }
      return;
    }
  }

  bool _regexAllowed(Token? previous) {
    if (previous == null) return true;
    switch (previous.type) {
      case TokenType.number ||
          TokenType.bigint ||
          TokenType.string ||
          TokenType.template ||
          TokenType.regex:
        return false;
      case TokenType.identifier:
        // `yield /re/` and `await /re/` take an operand; after any other name
        // a slash divides.
        return previous.text == 'yield' || previous.text == 'await';
      case TokenType.keyword:
        return switch (previous.text) {
          'this' || 'super' || 'null' || 'true' || 'false' => false,
          _ => true,
        };
      case TokenType.punctuator:
        return switch (previous.text) {
          ')' => _closedHead,
          ']' || '}' || '++' || '--' => false,
          _ => true,
        };
      case TokenType.eof:
        return true;
    }
  }

  Token _identifier(int start, bool newline) {
    final buffer = StringBuffer();
    while (_index < _source.length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == 0x5C && _peek(1) == 0x75) {
        _index += 2;
        buffer.writeCharCode(_unicodeEscape());
        continue;
      }
      if (!_isIdentPart(unit)) break;
      buffer.writeCharCode(unit);
      _index++;
    }
    final text = buffer.toString();
    final type = switch (_keywords.contains(text)) {
      true => TokenType.keyword,
      false => TokenType.identifier,
    };
    return Token(type, text, start, _index, _line, newlineBefore: newline);
  }

  int _unicodeEscape() {
    if (_peek(0) == 0x7B) {
      final close = _source.indexOf('}', _index);
      final value =
          int.tryParse(_source.substring(_index + 1, close), radix: 16) ??
          0xFFFD;
      _index = close + 1;
      return value;
    }
    final value =
        int.tryParse(_source.substring(_index, _index + 4), radix: 16) ??
        0xFFFD;
    _index += 4;
    return value;
  }

  Token _numberToken(int start, bool newline) {
    var value = 0.0;
    final first = _source.codeUnitAt(_index);
    final second = _peek(1) | 0x20;
    if (first == 0x30 && (second == 0x78 || second == 0x6F || second == 0x62)) {
      final radix = switch (second) {
        0x78 => 16,
        0x6F => 8,
        _ => 2,
      };
      _index += 2;
      final digitsStart = _index;
      while (_index < _source.length &&
          (_isHex(_source.codeUnitAt(_index)) ||
              _source.codeUnitAt(_index) == 0x5F)) {
        _index++;
      }
      final digits = _source.substring(digitsStart, _index).replaceAll('_', '');
      if (_peek(0) == 0x6E) {
        _index++;
        return _bigIntToken(
          BigInt.tryParse(digits, radix: radix) ?? BigInt.zero,
          start,
          newline,
        );
      }
      value = (int.tryParse(digits, radix: radix) ?? 0).toDouble();
      return _numberResult(value, start, newline);
    }
    if (first == 0x30 && _isDigit(_peek(1))) {
      // Legacy octal such as 017; a digit 8 or 9 makes it decimal (08).
      var end = _index;
      while (end < _source.length && _isDigit(_source.codeUnitAt(end))) {
        end++;
      }
      final digits = _source.substring(_index, end);
      if (!digits.contains(RegExp('[89]'))) {
        _index = end;
        value = (int.tryParse(digits, radix: 8) ?? 0).toDouble();
        return _numberResult(value, start, newline);
      }
    }
    while (_index < _source.length &&
        (_isDigit(_source.codeUnitAt(_index)) ||
            _source.codeUnitAt(_index) == 0x5F)) {
      _index++;
    }
    if (_peek(0) == 0x2E) {
      _index++;
      while (_index < _source.length &&
          (_isDigit(_source.codeUnitAt(_index)) ||
              _source.codeUnitAt(_index) == 0x5F)) {
        _index++;
      }
    }
    if ((_peek(0) | 0x20) == 0x65) {
      final sign = _peek(1);
      final hasDigits =
          _isDigit(sign) ||
          ((sign == 0x2B || sign == 0x2D) && _isDigit(_peek(2)));
      if (hasDigits) {
        _index += 2;
        while (_index < _source.length &&
            _isDigit(_source.codeUnitAt(_index))) {
          _index++;
        }
      }
    }
    final text = _source.substring(start, _index).replaceAll('_', '');
    if (_peek(0) == 0x6E && RegExp(r'^\d+$').hasMatch(text)) {
      _index++;
      return _bigIntToken(BigInt.parse(text), start, newline);
    }
    value = double.tryParse(text) ?? 0;
    return _numberResult(value, start, newline);
  }

  Token _bigIntToken(BigInt value, int start, bool newline) => Token(
    TokenType.bigint,
    _source.substring(start, _index),
    start,
    _index,
    _line,
    bigInt: value,
    newlineBefore: newline,
  );

  Token _numberResult(double value, int start, bool newline) {
    final isInteger =
        value == value.truncateToDouble() && value.abs() < 9007199254740992;
    final number = switch (isInteger) {
      true => value.toInt(),
      false => value,
    };
    return Token(
      TokenType.number,
      _source.substring(start, _index),
      start,
      _index,
      _line,
      number: number,
      newlineBefore: newline,
    );
  }

  Token _stringToken(int start, bool newline, int quote) {
    _index++;
    final buffer = StringBuffer();
    while (_index < _source.length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == quote) {
        _index++;
        return Token(
          TokenType.string,
          buffer.toString(),
          start,
          _index,
          _line,
          newlineBefore: newline,
        );
      }
      if (unit == 0x5C) {
        _index++;
        _escape(buffer);
        continue;
      }
      if (unit == 0x0A) {
        throw JsSyntaxError('Unterminated string', _line, offset: _index);
      }
      buffer.writeCharCode(unit);
      _index++;
    }
    throw JsSyntaxError('Unterminated string', _line, offset: _index);
  }

  void _escape(StringBuffer buffer) {
    if (_index >= _source.length) return;
    final unit = _source.codeUnitAt(_index++);
    switch (unit) {
      case 0x6E:
        buffer.write('\n');
      case 0x74:
        buffer.write('\t');
      case 0x72:
        buffer.write('\r');
      case 0x62:
        buffer.write('\b');
      case 0x66:
        buffer.write('\f');
      case 0x76:
        buffer.write('\v');
      case >= 0x30 && <= 0x37:
        // `\0` alone is NUL; `\101` is the legacy octal escape for "A".
        var value = unit - 0x30;
        final limit = switch (unit <= 0x33) {
          true => 2,
          false => 1,
        };
        var taken = 0;
        while (taken < limit &&
            _index < _source.length &&
            _source.codeUnitAt(_index) >= 0x30 &&
            _source.codeUnitAt(_index) <= 0x37) {
          value = value * 8 + (_source.codeUnitAt(_index) - 0x30);
          _index++;
          taken++;
        }
        buffer.writeCharCode(value);
      case 0x78:
        final value =
            int.tryParse(_source.substring(_index, _index + 2), radix: 16) ?? 0;
        _index += 2;
        buffer.writeCharCode(value);
      case 0x75:
        buffer.writeCharCode(_unicodeEscape());
      case 0x0D:
        if (_peek(0) == 0x0A) _index++;
        _line++;
      case 0x0A:
        _line++;
      default:
        buffer.writeCharCode(unit);
    }
  }

  Token _templateToken(int start, bool newline) {
    _index++;
    final strings = <String>[];
    final raws = <String>[];
    final expressions = <List<Token>>[];
    var cooked = StringBuffer();
    var rawStart = _index;
    while (_index < _source.length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == 0x60) {
        strings.add(cooked.toString());
        raws.add(_source.substring(rawStart, _index));
        _index++;
        return Token(
          TokenType.template,
          '',
          start,
          _index,
          _line,
          newlineBefore: newline,
          template: TemplateParts(strings, raws, expressions),
        );
      }
      if (unit == 0x24 && _peek(1) == 0x7B) {
        strings.add(cooked.toString());
        raws.add(_source.substring(rawStart, _index));
        cooked = StringBuffer();
        _index += 2;
        expressions.add(_expressionTokens());
        rawStart = _index;
        continue;
      }
      if (unit == 0x5C) {
        _index++;
        _escape(cooked);
        continue;
      }
      if (unit == 0x0A) _line++;
      cooked.writeCharCode(unit);
      _index++;
    }
    throw JsSyntaxError('Unterminated template', _line, offset: _index);
  }

  /// Tokenizes a `${...}` expression in place, up to its closing brace, so
  /// strings, regular expressions, comments and nested templates all lex the
  /// way they do anywhere else.
  List<Token> _expressionTokens() {
    final tokens = <Token>[];
    var depth = 0;
    while (true) {
      final token = _next(tokens.isEmpty ? null : tokens.last);
      if (token.type == TokenType.eof) {
        throw JsSyntaxError(
          'Unterminated template expression',
          _line,
          offset: _index,
        );
      }
      if (token.type == TokenType.punctuator) {
        if (token.text == '{') {
          depth++;
        } else if (token.text == '}') {
          if (depth == 0) {
            tokens.add(
              Token(TokenType.eof, '', token.start, token.start, _line),
            );
            return tokens;
          }
          depth--;
        }
      }
      tokens.add(token);
    }
  }

  Token? _regexToken(int start, bool newline) {
    var cursor = _index + 1;
    var inClass = false;
    while (cursor < _source.length) {
      final unit = _source.codeUnitAt(cursor);
      if (unit == 0x0A) return null;
      if (unit == 0x5C) {
        cursor += 2;
        continue;
      }
      if (unit == 0x5B) inClass = true;
      if (unit == 0x5D) inClass = false;
      if (unit == 0x2F && !inClass) break;
      cursor++;
    }
    if (cursor >= _source.length) return null;
    final pattern = _source.substring(_index + 1, cursor);
    cursor++;
    final flagsStart = cursor;
    while (cursor < _source.length &&
        _isIdentPart(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    final flags = _source.substring(flagsStart, cursor);
    _index = cursor;
    return Token(
      TokenType.regex,
      pattern,
      start,
      _index,
      _line,
      newlineBefore: newline,
      flags: flags,
    );
  }

  Token _punctuator(int start, bool newline, Token? previous) {
    final candidates = _punctuatorsByFirst[_source.codeUnitAt(_index)];
    for (final candidate in candidates ?? const <String>[]) {
      if (!_source.startsWith(candidate, _index)) continue;
      if (candidate == '?.' && _isDigit(_peek(2))) continue;
      if (candidate == '(') {
        // A `)` that closes `if (...)`, `for (...)`, `while (...)` or
        // `with (...)` is followed by a statement, so a `/` there starts a
        // regular expression.
        _parenHeads.add(
          previous != null &&
              previous.type == TokenType.keyword &&
              const {'if', 'for', 'while', 'with'}.contains(previous.text),
        );
      } else if (candidate == ')') {
        _closedHead = _parenHeads.isNotEmpty && _parenHeads.removeLast();
      }
      _index += candidate.length;
      return Token(
        TokenType.punctuator,
        candidate,
        start,
        _index,
        _line,
        newlineBefore: newline,
      );
    }
    throw JsSyntaxError(
      "Unexpected character '${_source[_index]}'",
      _line,
      offset: _index,
    );
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static bool _isHex(int unit) =>
      _isDigit(unit) || ((unit | 0x20) >= 0x61 && (unit | 0x20) <= 0x66);

  static bool _isIdentStart(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x24 ||
      unit == 0x5F ||
      unit == 0x5C ||
      unit > 0x7F &&
          unit != 0xA0 &&
          unit != 0xFEFF &&
          unit != 0x2028 &&
          unit != 0x2029;

  static bool _isIdentPart(int unit) => _isIdentStart(unit) || _isDigit(unit);
}
