import 'dart:typed_data';

import 'package:fluffy_js/src/lexer/name_table.dart';
import 'package:fluffy_js/src/lexer/token.dart';

/// Per-character facts for ASCII: 1 starts or continues an identifier, 2 is a
/// digit (which only continues one).
final Uint8List _charClass = () {
  final table = Uint8List(128);
  for (var unit = 0x41; unit <= 0x5A; unit++) {
    table[unit] = 1;
  }
  for (var unit = 0x61; unit <= 0x7A; unit++) {
    table[unit] = 1;
  }
  table[0x24] = 1;
  table[0x5F] = 1;
  for (var unit = 0x30; unit <= 0x39; unit++) {
    table[unit] = 2;
  }
  return table;
}();

/// A snapshot of where the lexer stands, to return to after a failed skip.
typedef LexerMark = (int index, int line, TokenType type, String text);

/// What [Lexer.skipBlock] learned about the text it passed over.
final class SkippedBlock {
  SkippedBlock(
    this.names,
    this.end,
    this.endLine,
    this.appendTargets,
    this.declared,
  );

  /// Names the block declares with `var` for itself: outside any function
  /// inside it, by a plain identifier. Every mention of one of them in the
  /// block means that variable, never one outside. A declaration the scan is
  /// unsure of is left out, which costs a cell at worst.
  final List<String> declared;

  /// Names that `name += ...` or `name = name + ...` appears to append to.
  final List<String> appendTargets;

  /// The distinct identifiers the block mentions, other than property names
  /// after a dot, plus `this` when it appears.
  final List<String> names;

  /// Offset just past the closing brace.
  final int end;

  /// Offset of the closing brace.
  int get closeBrace => end - 1;

  final int endLine;
}

/// Turns source text into tokens, deciding between division and regex
/// literals from the previous token.
final class Lexer {
  Lexer(this._source, {int line = 1, int start = 0, NameTable? names})
    : _line = line,
      _index = start,
      _length = _source.length,
      _names = names ?? NameTable();

  final String _source;
  final int _length;
  final NameTable _names;
  int _index;
  var _line = 1;
  var _newline = false;
  final List<bool> _parenHeads = [];
  var _closedHead = false;
  var _prevType = TokenType.eof;
  var _prevText = '';

  /// Where the next token starts, once trivia is skipped by a scan.
  int get index => _index;

  int get line => _line;

  /// The text the lexer reads.
  String get source => _source;

  NameTable get names => _names;

  /// Tokenizes the whole source, ending with an `eof` token.
  List<Token> tokenize() {
    final tokens = <Token>[];
    while (true) {
      final token = next();
      tokens.add(token);
      if (token.type == TokenType.eof) return tokens;
    }
  }

  /// Reads one token.
  Token next() => _scan(true) ?? _eof();

  Token _eof() => Token(TokenType.eof, '', _length, _length, _line, false);

  LexerMark mark() => (_index, _line, _prevType, _prevText);

  void reset(LexerMark mark) {
    _index = mark.$1;
    _line = mark.$2;
    _prevType = mark.$3;
    _prevText = mark.$4;
    _newline = false;
  }

  /// Passes over a block whose opening brace has just been read, up to and
  /// including its matching closing brace, without building tokens. Returns
  /// the names the block mentions, which a caller needs to know what an
  /// unparsed function can capture.
  SkippedBlock skipBlock() {
    var depth = 1;
    final found = <String>[];
    final appended = <String>[];
    _collected = found;
    _collectStamp = _names.newStamp();
    final source = _source;
    final length = _length;
    final names = _names;
    final stamp = _collectStamp;
    // The last three tokens, to spot `x += ...` and `x = x + ...`.
    var last = '';
    var lastIsName = false;
    var lastIsMember = false;
    var before = '';
    var beforeIsName = false;
    var earlier = '';
    // The brackets open here, by kind, and the levels at which the bodies of
    // functions inside the block start: a `var` there is theirs.
    var nest = 0;
    final kinds = <int>[];
    final inner = <int>[];
    final declared = <String>[];
    // Whether the last token was `if`, `for` and the like in a place where
    // only a statement can start, so the parenthesis after it is a head
    // and the brace after that a block, not a method named `if`.
    var headNext = false;
    var closedKind = _Bracket.paren;
    // The `var` statement being read, at the level it started, and whether
    // a declarator's name comes next.
    var declLevel = -1;
    var expectName = false;
    var lastLine = _line;
    try {
      while (true) {
        // Names, braces and the like make up most of the text; they are read
        // here without the general scan.
        final unit = switch (_index < length) {
          true => source.codeUnitAt(_index),
          false => 0,
        };
        if (unit == 0x20 || unit == 0x09 || unit == 0x0D) {
          _index++;
          continue;
        }
        if (unit == 0x0A) {
          _line++;
          _index++;
          continue;
        }
        final String text;
        var isName = false;
        var member = false;
        if (unit < 128 && _charClass[unit] == 1) {
          // An identifier that is plain ASCII, or whatever else the general
          // scan makes of it.
          final start = _index;
          var index = start;
          var hash = 0;
          while (index < length) {
            final inner = source.codeUnitAt(index);
            if (inner >= 128 || _charClass[inner] == 0) break;
            hash = (hash * 31 + inner) & 0x3fffffff;
            index++;
          }
          final next = switch (index < length) {
            true => source.codeUnitAt(index),
            false => 0,
          };
          if (next == 0x5C || next >= 128) {
            _scan(false);
            text = _prevText;
            isName = _prevType == TokenType.identifier;
            member = isName && _memberAccess;
          } else {
            final slot = names.find(source, start, index, hash);
            final name = names.nameAt(slot);
            final reserved = names.isReserved(slot);
            member =
                _prevType == TokenType.punctuator &&
                (identical(_prevText, '.') || identical(_prevText, '?.'));
            final wanted = switch (reserved) {
              true => identical(name, 'this') || identical(name, 'import'),
              false => !member,
            };
            if (wanted && names.firstSight(slot, stamp)) found.add(name);
            _index = index;
            _prevType = switch (reserved) {
              true => TokenType.keyword,
              false => TokenType.identifier,
            };
            _prevText = name;
            text = name;
            isName = !reserved;
            member = isName && member;
          }
        } else if (unit == 0x28 ||
            unit == 0x29 ||
            unit == 0x3B ||
            unit == 0x2C ||
            unit == 0x7B ||
            unit == 0x7D ||
            unit == 0x5B ||
            unit == 0x5D ||
            unit == 0x3A) {
          text = switch (unit) {
            0x28 => '(',
            0x29 => ')',
            0x3B => ';',
            0x2C => ',',
            0x7B => '{',
            0x7D => '}',
            0x5B => '[',
            0x5D => ']',
            _ => ':',
          };
          if (unit == 0x28) {
            final previous = _prevText;
            _parenHeads.add(
              _prevType == TokenType.keyword &&
                  (identical(previous, 'if') ||
                      identical(previous, 'for') ||
                      identical(previous, 'while') ||
                      identical(previous, 'with')),
            );
          } else if (unit == 0x29) {
            _closedHead = _parenHeads.isNotEmpty && _parenHeads.removeLast();
          }
          _index++;
          _prevType = TokenType.punctuator;
          _prevText = text;
        } else {
          _scan(false);
          text = _prevText;
          isName = _prevType == TokenType.identifier;
          member = isName && _memberAccess;
        }
        final isHead = headNext;
        headNext = false;
        if (_prevType == TokenType.punctuator) {
          if (identical(text, '{')) {
            final kind = _Bracket.braceKind(last, closedKind, kinds);
            if (kind == _Bracket.function) inner.add(nest);
            kinds.add(kind);
            nest++;
          } else if (identical(text, '(')) {
            kinds.add(switch (isHead) {
              true => _Bracket.head,
              false => _Bracket.paren,
            });
            nest++;
          } else if (identical(text, '[')) {
            kinds.add(_Bracket.paren);
            nest++;
          } else if (identical(text, '}') ||
              identical(text, ')') ||
              identical(text, ']')) {
            if (kinds.isNotEmpty) closedKind = kinds.removeLast();
            nest--;
            if (inner.isNotEmpty && inner.last == nest) inner.removeLast();
          }
        } else if (_prevType == TokenType.keyword &&
            _Bracket.heads.contains(text) &&
            !identical(last, '.') &&
            !identical(last, '?.')) {
          headNext = _Bracket.inStatements(kinds);
        }
        if (inner.isEmpty) {
          if (declLevel < 0) {
            if (_prevType == TokenType.keyword && identical(text, 'var')) {
              declLevel = nest;
              expectName = true;
            }
          } else if (nest < declLevel) {
            declLevel = -1;
          } else if (expectName) {
            if (isName && nest == declLevel) declared.add(text);
            expectName = false;
          } else if (nest == declLevel) {
            final isComma = identical(text, ',');
            final ends =
                identical(text, ';') ||
                (_prevType == TokenType.keyword && identical(text, 'in')) ||
                (_line != lastLine && !isComma);
            if (ends) {
              declLevel = -1;
            } else if (isComma) {
              expectName = true;
            }
          }
        }
        lastLine = _line;
        switch (_prevType) {
          case TokenType.eof:
            throw JsSyntaxError("Expected '}'", _line, offset: _index);
          case TokenType.punctuator:
            if (identical(text, '{')) {
              depth++;
            } else if (identical(text, '}')) {
              depth--;
              if (depth == 0) {
                return SkippedBlock(found, _index, _line, appended, declared);
              }
            } else if (lastIsName && !lastIsMember) {
              final selfAppend =
                  identical(text, '+') &&
                  identical(before, '=') &&
                  beforeIsName &&
                  identical(earlier, last);
              if (identical(text, '+=') || selfAppend) appended.add(last);
            }
          default:
            break;
        }
        earlier = before;
        before = last;
        beforeIsName = lastIsName;
        last = text;
        lastIsName = isName;
        lastIsMember = member;
      }
    } finally {
      _collected = null;
    }
  }

  /// Where a skip gathers the names it sees, or null when not skipping.
  List<String>? _collected;
  var _collectStamp = 0;

  /// Whether the identifier last scanned followed a dot, so it names a
  /// property rather than a variable. Kept only while skipping.
  var _memberAccess = false;

  Token? _scan(bool build) {
    // Most tokens follow another with nothing but a space between.
    if (_index < _length) {
      final next = _source.codeUnitAt(_index);
      if (next <= 0x20 || next == 0x2F || next >= 0x80) _skipTrivia();
    }
    final start = _index;
    final newline = _newline;
    _newline = false;
    if (start >= _length) {
      _prevType = TokenType.eof;
      _prevText = '';
      return switch (build) {
        true => Token(TokenType.eof, '', start, start, _line, newline),
        false => null,
      };
    }
    final unit = _source.codeUnitAt(start);
    if (unit < 128) {
      if (_charClass[unit] == 1) return _identifier(start, newline, build);
      if (_charClass[unit] == 2) return _numberToken(start, newline, build);
      switch (unit) {
        case 0x2E:
          if (_isDigit(_peek(1))) return _numberToken(start, newline, build);
        case 0x22 || 0x27:
          return _stringToken(start, newline, unit, build);
        case 0x60:
          return _templateToken(start, newline, build);
        case 0x5C:
          return _identifier(start, newline, build);
        case 0x2F:
          if (_regexAllowed()) {
            final regex = _regexToken(start, newline, build);
            if (regex != null || _prevType == TokenType.regex) return regex;
          }
      }
      return _punctuator(start, newline, unit, build);
    }
    if (unit != 0xA0 && unit != 0xFEFF && unit != 0x2028 && unit != 0x2029) {
      return _identifier(start, newline, build);
    }
    return _punctuator(start, newline, unit, build);
  }

  int _peek(int offset) {
    final position = _index + offset;
    if (position >= _length) return 0;
    return _source.codeUnitAt(position);
  }

  void _skipTrivia() {
    final source = _source;
    final length = _length;
    var index = _index;
    while (index < length) {
      final unit = source.codeUnitAt(index);
      if (unit == 0x20 || unit == 0x09 || unit == 0x0D) {
        index++;
        continue;
      }
      if (unit == 0x0A) {
        _line++;
        _newline = true;
        index++;
        continue;
      }
      if (unit == 0x2F && index + 1 < length) {
        final next = source.codeUnitAt(index + 1);
        if (next == 0x2F) {
          index += 2;
          while (index < length && source.codeUnitAt(index) != 0x0A) {
            index++;
          }
          continue;
        }
        if (next == 0x2A) {
          index += 2;
          while (index < length) {
            final inner = source.codeUnitAt(index);
            if (inner == 0x2A &&
                index + 1 < length &&
                source.codeUnitAt(index + 1) == 0x2F) {
              break;
            }
            if (inner == 0x0A) {
              _line++;
              _newline = true;
            }
            index++;
          }
          index += 2;
          continue;
        }
        break;
      }
      if (unit == 0x0B ||
          unit == 0x0C ||
          unit == 0xA0 ||
          unit == 0xFEFF ||
          unit == 0x2028 ||
          unit == 0x2029) {
        if (unit == 0x2028 || unit == 0x2029) _newline = true;
        index++;
        continue;
      }
      if (unit == 0x23 &&
          index == 0 &&
          index + 1 < length &&
          source.codeUnitAt(1) == 0x21) {
        while (index < length && source.codeUnitAt(index) != 0x0A) {
          index++;
        }
        continue;
      }
      break;
    }
    _index = index;
  }

  /// Set by the parser while it reads the token after a `}` that ends a
  /// statement, a block or a function declaration, where a slash starts a
  /// regular expression rather than dividing.
  var statementBraceBefore = false;

  bool _regexAllowed() {
    switch (_prevType) {
      case TokenType.number ||
          TokenType.bigint ||
          TokenType.string ||
          TokenType.template ||
          TokenType.regex:
        return false;
      case TokenType.identifier:
        // `yield /re/` and `await /re/` take an operand; after any other name
        // a slash divides.
        return _prevText == 'yield' || _prevText == 'await';
      case TokenType.keyword:
        final text = _prevText;
        return !(identical(text, 'this') ||
            identical(text, 'super') ||
            identical(text, 'null') ||
            identical(text, 'true') ||
            identical(text, 'false'));
      case TokenType.punctuator:
        final text = _prevText;
        if (identical(text, ')')) return _closedHead;
        if (identical(text, '}')) return statementBraceBefore;
        return !(identical(text, ']') ||
            identical(text, '}') ||
            identical(text, '++') ||
            identical(text, '--'));
      case TokenType.eof:
        return true;
    }
  }

  Token? _identifier(int start, bool newline, bool build) {
    final source = _source;
    final length = _length;
    var index = start;
    var hash = 0;
    var escaped = false;
    while (index < length) {
      final unit = source.codeUnitAt(index);
      if (unit < 128) {
        if (_charClass[unit] != 0) {
          hash = (hash * 31 + unit) & 0x3fffffff;
          index++;
          continue;
        }
        escaped = unit == 0x5C;
        break;
      }
      if (unit == 0xA0 || unit == 0xFEFF || unit == 0x2028 || unit == 0x2029) {
        break;
      }
      hash = (hash * 31 + unit) & 0x3fffffff;
      index++;
    }
    _index = switch (escaped) {
      true => start,
      false => index,
    };
    final slot = switch (escaped) {
      true => _names.intern(_escapedIdentifier()),
      false => _names.find(source, start, index, hash),
    };
    final text = _names.nameAt(slot);
    final reserved = _names.isReserved(slot);
    final type = switch (reserved) {
      true => TokenType.keyword,
      false => TokenType.identifier,
    };
    final collected = _collected;
    if (collected != null) {
      final member =
          _prevType == TokenType.punctuator &&
          (identical(_prevText, '.') || identical(_prevText, '?.'));
      _memberAccess = member;
      final wanted = switch (reserved) {
        true => identical(text, 'this') || identical(text, 'import'),
        false => !member,
      };
      if (wanted && _names.firstSight(slot, _collectStamp)) {
        collected.add(text);
      }
    }
    _prevType = type;
    _prevText = text;
    if (!build) return null;
    return Token(type, text, start, _index, _line, newline);
  }

  String _escapedIdentifier() {
    final buffer = StringBuffer();
    while (_index < _length) {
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
    return buffer.toString();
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

  Token? _numberToken(int start, bool newline, bool build) {
    final source = _source;
    final length = _length;
    final first = source.codeUnitAt(start);
    var index = start;
    // Plain decimal integers are most numbers; read them without a substring.
    if (first != 0x2E) {
      var value = 0;
      var digits = 0;
      while (index < length) {
        final unit = source.codeUnitAt(index);
        if (unit < 0x30 || unit > 0x39) break;
        value = value * 10 + (unit - 0x30);
        digits++;
        index++;
      }
      final follower = switch (index < length) {
        true => source.codeUnitAt(index),
        false => 0,
      };
      final plain =
          digits <= 15 &&
          !(first == 0x30 && digits > 1) &&
          follower != 0x2E &&
          follower != 0x5F &&
          follower != 0x6E &&
          (follower | 0x20) != 0x65 &&
          !(first == 0x30 &&
              ((follower | 0x20) == 0x78 ||
                  (follower | 0x20) == 0x6F ||
                  (follower | 0x20) == 0x62)) &&
          (follower >= 128 || _charClass[follower] == 0);
      if (plain) {
        _index = index;
        _prevType = TokenType.number;
        _prevText = '';
        return switch (build) {
          true => NumberToken(start, index, _line, newline, value),
          false => null,
        };
      }
    }
    return _numberSlow(start, newline, build);
  }

  Token? _numberSlow(int start, bool newline, bool build) {
    _index = start;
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
      while (_index < _length &&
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
      var decimal = false;
      while (end < _length && _isDigit(_source.codeUnitAt(end))) {
        final unit = _source.codeUnitAt(end);
        if (unit == 0x38 || unit == 0x39) decimal = true;
        end++;
      }
      if (!decimal) {
        final digits = _source.substring(_index, end);
        _index = end;
        value = (int.tryParse(digits, radix: 8) ?? 0).toDouble();
        return _numberResult(value, start, newline);
      }
    }
    while (_index < _length &&
        (_isDigit(_source.codeUnitAt(_index)) ||
            _source.codeUnitAt(_index) == 0x5F)) {
      _index++;
    }
    var isDecimalInteger = true;
    if (_peek(0) == 0x2E) {
      isDecimalInteger = false;
      _index++;
      while (_index < _length &&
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
        isDecimalInteger = false;
        _index += 2;
        while (_index < _length && _isDigit(_source.codeUnitAt(_index))) {
          _index++;
        }
      }
    }
    final text = _source.substring(start, _index).replaceAll('_', '');
    if (_peek(0) == 0x6E && isDecimalInteger) {
      _index++;
      return _bigIntToken(BigInt.parse(text), start, newline);
    }
    value = double.tryParse(text) ?? 0;
    return _numberResult(value, start, newline);
  }

  Token _bigIntToken(BigInt value, int start, bool newline) {
    _prevType = TokenType.bigint;
    _prevText = '';
    return BigIntToken(
      _source.substring(start, _index),
      start,
      _index,
      _line,
      newline,
      value,
    );
  }

  Token _numberResult(double value, int start, bool newline) {
    final isInteger =
        value == value.truncateToDouble() && value.abs() < 9007199254740992;
    final number = switch (isInteger) {
      true => value.toInt(),
      false => value,
    };
    _prevType = TokenType.number;
    _prevText = '';
    return NumberToken(start, _index, _line, newline, number);
  }

  Token? _stringToken(int start, bool newline, int quote, bool build) {
    final source = _source;
    final length = _length;
    var index = start + 1;
    var hash = 0;
    while (index < length) {
      final unit = source.codeUnitAt(index);
      if (unit == quote) {
        _index = index + 1;
        _prevType = TokenType.string;
        _prevText = '';
        if (!build) return null;
        final size = index - start - 1;
        final text = switch (size <= 40) {
          true => _names.nameAt(_names.find(source, start + 1, index, hash)),
          false => source.substring(start + 1, index),
        };
        return Token(TokenType.string, text, start, _index, _line, newline);
      }
      if (unit == 0x5C || unit == 0x0A) break;
      hash = (hash * 31 + unit) & 0x3fffffff;
      index++;
    }
    return _stringSlow(start, newline, quote, index, build);
  }

  /// A string with an escape in it, or the unterminated one the fast scan
  /// stopped at.
  Token? _stringSlow(int start, bool newline, int quote, int from, bool build) {
    final buffer = switch (build) {
      true => StringBuffer(_source.substring(start + 1, from)),
      false => null,
    };
    _index = from;
    while (_index < _length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == quote) {
        _index++;
        _prevType = TokenType.string;
        _prevText = '';
        if (buffer == null) return null;
        return Token(
          TokenType.string,
          buffer.toString(),
          start,
          _index,
          _line,
          newline,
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
      buffer?.writeCharCode(unit);
      _index++;
    }
    throw JsSyntaxError('Unterminated string', _line, offset: _index);
  }

  /// Reads the escape after a backslash. A null [buffer] only advances.
  void _escape(StringBuffer? buffer) {
    if (_index >= _length) return;
    final unit = _source.codeUnitAt(_index++);
    switch (unit) {
      case 0x6E:
        buffer?.write('\n');
      case 0x74:
        buffer?.write('\t');
      case 0x72:
        buffer?.write('\r');
      case 0x62:
        buffer?.write('\b');
      case 0x66:
        buffer?.write('\f');
      case 0x76:
        buffer?.write('\v');
      case >= 0x30 && <= 0x37:
        // `\0` alone is NUL; `\101` is the legacy octal escape for "A".
        var value = unit - 0x30;
        final limit = switch (unit <= 0x33) {
          true => 2,
          false => 1,
        };
        var taken = 0;
        while (taken < limit &&
            _index < _length &&
            _source.codeUnitAt(_index) >= 0x30 &&
            _source.codeUnitAt(_index) <= 0x37) {
          value = value * 8 + (_source.codeUnitAt(_index) - 0x30);
          _index++;
          taken++;
        }
        buffer?.writeCharCode(value);
      case 0x78:
        if (buffer == null) return;
        final value =
            int.tryParse(_source.substring(_index, _index + 2), radix: 16) ?? 0;
        _index += 2;
        buffer.writeCharCode(value);
      case 0x75:
        if (buffer == null) return;
        buffer.writeCharCode(_unicodeEscape());
      case 0x0D:
        if (_peek(0) == 0x0A) _index++;
        _line++;
      case 0x0A:
        _line++;
      default:
        buffer?.writeCharCode(unit);
    }
  }

  Token? _templateToken(int start, bool newline, bool build) {
    _index++;
    final strings = <String>[];
    final raws = <String>[];
    final expressions = <List<Token>>[];
    var cooked = switch (build) {
      true => StringBuffer(),
      false => null,
    };
    var rawStart = _index;
    while (_index < _length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == 0x60) {
        if (build) {
          strings.add(cooked?.toString() ?? '');
          raws.add(_source.substring(rawStart, _index));
        }
        _index++;
        _prevType = TokenType.template;
        _prevText = '';
        if (!build) return null;
        return TemplateToken(
          start,
          _index,
          _line,
          newline,
          TemplateParts(strings, raws, expressions),
        );
      }
      if (unit == 0x24 && _peek(1) == 0x7B) {
        if (build) {
          strings.add(cooked?.toString() ?? '');
          raws.add(_source.substring(rawStart, _index));
          cooked = StringBuffer();
        }
        _index += 2;
        switch (build) {
          case true:
            expressions.add(_expressionTokens());
          case false:
            _skipExpression();
        }
        rawStart = _index;
        continue;
      }
      if (unit == 0x5C) {
        _index++;
        _escape(cooked);
        continue;
      }
      if (unit == 0x0A) _line++;
      cooked?.writeCharCode(unit);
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
    _prevType = TokenType.eof;
    _prevText = '';
    while (true) {
      final token = _scan(true) ?? _eof();
      if (token.type == TokenType.eof) {
        throw JsSyntaxError(
          'Unterminated template expression',
          _line,
          offset: _index,
        );
      }
      if (token.type == TokenType.punctuator) {
        if (identical(token.text, '{')) {
          depth++;
        } else if (identical(token.text, '}')) {
          if (depth == 0) {
            tokens.add(
              Token(TokenType.eof, '', token.start, token.start, _line, false),
            );
            return tokens;
          }
          depth--;
        }
      }
      tokens.add(token);
    }
  }

  /// Passes over a `${...}` expression without building tokens.
  void _skipExpression() {
    var depth = 0;
    _prevType = TokenType.eof;
    _prevText = '';
    while (true) {
      _scan(false);
      switch (_prevType) {
        case TokenType.eof:
          throw JsSyntaxError(
            'Unterminated template expression',
            _line,
            offset: _index,
          );
        case TokenType.punctuator:
          if (identical(_prevText, '{')) {
            depth++;
          } else if (identical(_prevText, '}')) {
            if (depth == 0) return;
            depth--;
          }
        default:
          break;
      }
    }
  }

  Token? _regexToken(int start, bool newline, bool build) {
    var cursor = _index + 1;
    var inClass = false;
    while (cursor < _length) {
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
    if (cursor >= _length) return null;
    final patternEnd = cursor;
    cursor++;
    final flagsStart = cursor;
    while (cursor < _length && _isIdentPart(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    _index = cursor;
    _prevType = TokenType.regex;
    _prevText = '';
    if (!build) return null;
    return RegexToken(
      _source.substring(start + 1, patternEnd),
      start,
      _index,
      _line,
      newline,
      _source.substring(flagsStart, cursor),
    );
  }

  Token? _punctuator(int start, bool newline, int unit, bool build) {
    final String text;
    switch (unit) {
      case 0x7B:
        text = '{';
      case 0x7D:
        text = '}';
      case 0x28:
        text = '(';
      case 0x29:
        text = ')';
      case 0x5B:
        text = '[';
      case 0x5D:
        text = ']';
      case 0x3B:
        text = ';';
      case 0x2C:
        text = ',';
      case 0x7E:
        text = '~';
      case 0x3A:
        text = ':';
      case 0x40:
        text = '@';
      case 0x23:
        text = '#';
      case 0x2E:
        text = switch (_peek(1) == 0x2E && _peek(2) == 0x2E) {
          true => '...',
          false => '.',
        };
      case 0x3C:
        text = switch (_peek(1)) {
          0x3C => switch (_peek(2) == 0x3D) {
            true => '<<=',
            false => '<<',
          },
          0x3D => '<=',
          _ => '<',
        };
      case 0x3E:
        text = switch (_peek(1)) {
          0x3E => switch (_peek(2)) {
            0x3E => switch (_peek(3) == 0x3D) {
              true => '>>>=',
              false => '>>>',
            },
            0x3D => '>>=',
            _ => '>>',
          },
          0x3D => '>=',
          _ => '>',
        };
      case 0x3D:
        text = switch (_peek(1)) {
          0x3D => switch (_peek(2) == 0x3D) {
            true => '===',
            false => '==',
          },
          0x3E => '=>',
          _ => '=',
        };
      case 0x21:
        text = switch (_peek(1) == 0x3D) {
          true => switch (_peek(2) == 0x3D) {
            true => '!==',
            false => '!=',
          },
          false => '!',
        };
      case 0x2B:
        text = switch (_peek(1)) {
          0x2B => '++',
          0x3D => '+=',
          _ => '+',
        };
      case 0x2D:
        text = switch (_peek(1)) {
          0x2D => '--',
          0x3D => '-=',
          _ => '-',
        };
      case 0x2A:
        text = switch (_peek(1)) {
          0x2A => switch (_peek(2) == 0x3D) {
            true => '**=',
            false => '**',
          },
          0x3D => '*=',
          _ => '*',
        };
      case 0x2F:
        text = switch (_peek(1) == 0x3D) {
          true => '/=',
          false => '/',
        };
      case 0x25:
        text = switch (_peek(1) == 0x3D) {
          true => '%=',
          false => '%',
        };
      case 0x26:
        text = switch (_peek(1)) {
          0x26 => switch (_peek(2) == 0x3D) {
            true => '&&=',
            false => '&&',
          },
          0x3D => '&=',
          _ => '&',
        };
      case 0x7C:
        text = switch (_peek(1)) {
          0x7C => switch (_peek(2) == 0x3D) {
            true => '||=',
            false => '||',
          },
          0x3D => '|=',
          _ => '|',
        };
      case 0x5E:
        text = switch (_peek(1) == 0x3D) {
          true => '^=',
          false => '^',
        };
      case 0x3F:
        text = switch (_peek(1)) {
          0x3F => switch (_peek(2) == 0x3D) {
            true => '??=',
            false => '??',
          },
          0x2E => switch (_isDigit(_peek(2))) {
            true => '?',
            false => '?.',
          },
          _ => '?',
        };
      default:
        throw JsSyntaxError(
          "Unexpected character '${_source[_index]}'",
          _line,
          offset: _index,
        );
    }
    if (identical(text, '(')) {
      // A `)` that closes `if (...)`, `for (...)`, `while (...)` or
      // `with (...)` is followed by a statement, so a `/` there starts a
      // regular expression.
      final previous = _prevText;
      _parenHeads.add(
        _prevType == TokenType.keyword &&
            (identical(previous, 'if') ||
                identical(previous, 'for') ||
                identical(previous, 'while') ||
                identical(previous, 'with')),
      );
    } else if (identical(text, ')')) {
      _closedHead = _parenHeads.isNotEmpty && _parenHeads.removeLast();
    }
    _index += text.length;
    _prevType = TokenType.punctuator;
    _prevText = text;
    if (!build) return null;
    return Token(TokenType.punctuator, text, start, _index, _line, newline);
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static bool _isHex(int unit) =>
      _isDigit(unit) || ((unit | 0x20) >= 0x61 && (unit | 0x20) <= 0x66);

  static bool _isIdentPart(int unit) => switch (unit < 128) {
    true => _charClass[unit] != 0 || unit == 0x5C,
    false => unit != 0xA0 && unit != 0xFEFF && unit != 0x2028 && unit != 0x2029,
  };
}

/// What a bracket a skipped block opens is, for telling a block of the
/// enclosing function from the body of a function inside it.
abstract final class _Bracket {
  static const int paren = 0;

  /// The parenthesis after `if`, `for`, `while`, `with`, `switch` or
  /// `catch` where a statement starts.
  static const int head = 1;

  /// A block: statements of the function around it.
  static const int block = 2;

  /// The body of a function, method, arrow or static block inside.
  static const int function = 3;

  /// An object literal, a class body, or a brace not worth telling apart.
  static const int other = 4;

  static const Set<String> heads = {
    'if',
    'for',
    'while',
    'with',
    'switch',
    'catch',
  };

  /// Whether the innermost open bracket holds statements: a keyword there
  /// starts one rather than naming a method.
  static bool inStatements(List<int> kinds) =>
      kinds.isEmpty || kinds.last == block || kinds.last == function;

  /// The kind of a `{` that follows [last], with [closed] the kind of the
  /// bracket the last `)` closed. Anything unsure is a function, whose
  /// declarations then count for nothing.
  static int braceKind(String last, int closed, List<int> kinds) {
    if (identical(last, ')')) {
      return switch (closed == head) {
        true => block,
        false => function,
      };
    }
    if (identical(last, '=>') || identical(last, 'static')) return function;
    final startsBlock =
        identical(last, 'else') ||
        identical(last, 'do') ||
        identical(last, 'try') ||
        identical(last, 'finally') ||
        (inStatements(kinds) &&
            (identical(last, '{') ||
                identical(last, '}') ||
                identical(last, ';')));
    return switch (startsBlock) {
      true => block,
      false => other,
    };
  }
}
