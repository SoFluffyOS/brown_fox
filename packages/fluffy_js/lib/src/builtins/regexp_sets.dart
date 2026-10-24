/// Rewrites the character classes of a pattern written for the `v` flag,
/// whose classes can nest and combine with `--` (difference), `&&`
/// (intersection) and `\q{...}` strings, into plain syntax Dart's engine
/// reads: a union becomes an alternation and the other operations become
/// lookaheads in front of a one-character class.
String translateUnicodeSets(String pattern) =>
    _SetTranslator(pattern).translate();

/// A set of matches: whole strings of other than one code point, and one
/// regular expression fragment that matches any single member code point.
final class _CharSet {
  _CharSet({List<(String, int)>? strings, this.single})
    : strings = strings ?? [];

  /// Alternatives that are not one code point long: pattern text and the
  /// number of code points it matches.
  final List<(String, int)> strings;

  /// Pattern text matching one code point of the set, or null for none.
  final String? single;

  bool containsString(String text) =>
      strings.any((alternative) => alternative.$1 == text);

  /// The pattern text matching the set, trying longer strings first.
  String toPattern() {
    final ordered = [...strings]..sort((a, b) => b.$2.compareTo(a.$2));
    final alternatives = [
      for (final (text, _) in ordered) text,
      ?single,
    ];
    if (alternatives.isEmpty) return '(?!)';
    return '(?:${alternatives.join('|')})';
  }
}

final class _SetTranslator {
  _SetTranslator(this._pattern);

  final String _pattern;
  var _index = 0;

  String translate() {
    final out = StringBuffer();
    while (_index < _pattern.length) {
      final char = _pattern[_index];
      switch (char) {
        case r'\':
          out.write(_pattern.substring(_index, _index + 2));
          _index += 2;
        case '[':
          _index++;
          out.write(_classPattern());
        default:
          out.write(char);
          _index++;
      }
    }
    return out.toString();
  }

  String _classPattern() {
    final negated = _peek('^');
    if (negated) _index++;
    final set = _expression();
    _expect(']');
    final body = set.toPattern();
    if (!negated) return body;
    return r'(?:(?!'
        '$body'
        r')[\s\S])';
  }

  bool _peek(String text) => _pattern.startsWith(text, _index);

  void _expect(String text) {
    if (!_peek(text)) {
      throw FormatException('Unterminated character class', _pattern, _index);
    }
    _index += text.length;
  }

  /// A class's contents up to its closing bracket: a union of operands and
  /// ranges, or operands joined by one kind of operator.
  _CharSet _expression() {
    final union = <_CharSet>[];
    var firstWasRange = false;
    while (_index < _pattern.length && !_peek(']')) {
      if (_peek('&&') || _peek('--')) {
        if (union.length != 1 || firstWasRange) {
          throw FormatException(
            'Invalid set operation in character class',
            _pattern,
            _index,
          );
        }
        return _operations(union.single);
      }
      union.add(_operandOrRange());
      if (union.length == 1) firstWasRange = _wasRange;
    }
    return _union(union);
  }

  _CharSet _operations(_CharSet first) {
    var result = first;
    while (_peek('&&') || _peek('--')) {
      final intersect = _peek('&&');
      _index += 2;
      final right = _operand();
      result = switch (intersect) {
        true => _intersection(result, right),
        false => _difference(result, right),
      };
    }
    return result;
  }

  _CharSet _union(List<_CharSet> parts) {
    final strings = [for (final part in parts) ...part.strings];
    final singles = [
      for (final part in parts)
        if (part.single != null) part.single!,
    ];
    return _CharSet(
      strings: strings,
      single: switch (singles.length) {
        0 => null,
        1 => singles.single,
        _ => '(?:${singles.join('|')})',
      },
    );
  }

  _CharSet _intersection(_CharSet left, _CharSet right) {
    final strings = [
      for (final alternative in left.strings)
        if (right.containsString(alternative.$1)) alternative,
    ];
    final leftSingle = left.single;
    final rightSingle = right.single;
    return _CharSet(
      strings: strings,
      single: switch ((leftSingle, rightSingle)) {
        (final String a, final String b) => '(?:(?=$b)$a)',
        _ => null,
      },
    );
  }

  _CharSet _difference(_CharSet left, _CharSet right) {
    final strings = [
      for (final alternative in left.strings)
        if (!right.containsString(alternative.$1)) alternative,
    ];
    final leftSingle = left.single;
    final rightSingle = right.single;
    return _CharSet(
      strings: strings,
      single: switch ((leftSingle, rightSingle)) {
        (final String a, final String b) => '(?:(?!$b)$a)',
        (final String a, null) => a,
        _ => null,
      },
    );
  }

  /// Whether the last [_operandOrRange] read a range.
  var _wasRange = false;

  _CharSet _operandOrRange() {
    final start = _index;
    final first = _operand();
    final isRange = _peek('-') && !_peek('--') && _isSingleCharacter(start);
    _wasRange = isRange;
    if (!isRange) return first;
    _index++;
    final from = _pattern.substring(start, _index - 1);
    final endStart = _index;
    _operand();
    final to = _pattern.substring(endStart, _index);
    _wasRange = true;
    return _CharSet(single: '[${_classAtom(from)}-${_classAtom(to)}]');
  }

  /// Whether the operand read from [start] was a single character or escape,
  /// the only kind a range can start from.
  bool _isSingleCharacter(int start) {
    final text = _pattern.substring(start, _index);
    if (text.startsWith('[') || text.startsWith(r'\q')) return false;
    if (text.length == 1) return true;
    if (!text.startsWith(r'\')) return false;
    final kind = text[1];
    return !r'dDwWsSpP'.contains(kind);
  }

  /// One operand: a nested class, a string disjunction, or a character.
  _CharSet _operand() {
    if (_index >= _pattern.length) {
      throw FormatException('Unterminated character class', _pattern, _index);
    }
    final char = _pattern[_index];
    if (char == '[') {
      _index++;
      final negated = _peek('^');
      if (negated) _index++;
      final inner = _expression();
      _expect(']');
      if (!negated) return inner;
      return _CharSet(
        single:
            r'(?:(?!'
            '${inner.toPattern()}'
            r')[\s\S])',
      );
    }
    if (char == r'\') return _escape();
    final high = char.codeUnitAt(0);
    final isPair =
        high >= 0xD800 &&
        high <= 0xDBFF &&
        _index + 1 < _pattern.length &&
        _pattern.codeUnitAt(_index + 1) >= 0xDC00 &&
        _pattern.codeUnitAt(_index + 1) <= 0xDFFF;
    final width = switch (isPair) {
      true => 2,
      false => 1,
    };
    final text = _pattern.substring(_index, _index + width);
    _index += width;
    return _CharSet(single: _literal(text));
  }

  _CharSet _escape() {
    final kind = _pattern[_index + 1];
    if (kind == 'q') {
      _index += 2;
      return _disjunction();
    }
    final start = _index;
    _index += 2;
    final isPunctuation = !RegExp(r'[A-Za-z0-9]').hasMatch(kind);
    if (isPunctuation) return _CharSet(single: _literal(kind));
    switch (kind) {
      case 'p' || 'P':
        if (_peek('{')) _index = _pattern.indexOf('}', _index) + 1;
      case 'u':
        if (_peek('{')) {
          _index = _pattern.indexOf('}', _index) + 1;
        } else {
          _index += 4;
        }
      case 'x':
        _index += 2;
      case 'c':
        _index += 1;
    }
    final text = _pattern.substring(start, _index);
    return _CharSet(
      single: switch (text) {
        r'\b' => r'\x08',
        _ => text,
      },
    );
  }

  /// `\q{abc|d|}`: alternatives, the single-character ones joining the
  /// class's one-character part.
  _CharSet _disjunction() {
    _expect('{');
    final close = _pattern.indexOf('}', _index);
    final body = _pattern.substring(_index, close);
    _index = close + 1;
    final strings = <(String, int)>[];
    final singles = <String>[];
    for (final alternative in body.split('|')) {
      final pieces = _pieces(alternative);
      switch (pieces.length) {
        case 1:
          singles.add(pieces.single);
        default:
          strings.add((pieces.join(), pieces.length));
      }
    }
    return _CharSet(
      strings: strings,
      single: switch (singles.length) {
        0 => null,
        1 => singles.single,
        _ => '(?:${singles.join('|')})',
      },
    );
  }

  /// The characters and escapes of [text], as pattern text each.
  List<String> _pieces(String text) {
    final pieces = <String>[];
    var at = 0;
    while (at < text.length) {
      final char = text[at];
      if (char == r'\' && at + 1 < text.length) {
        var end = at + 2;
        switch (text[at + 1]) {
          case 'u':
            end = switch (text.startsWith('{', end)) {
              true => text.indexOf('}', end) + 1,
              false => end + 4,
            };
          case 'x':
            end = at + 4;
        }
        pieces.add(text.substring(at, end));
        at = end;
        continue;
      }
      final units = switch (char.codeUnitAt(0) >= 0xD800 &&
          char.codeUnitAt(0) <= 0xDBFF) {
        true => 2,
        false => 1,
      };
      pieces.add(_literal(text.substring(at, at + units)));
      at += units;
    }
    return pieces;
  }

  /// Pattern text matching exactly the character [char].
  String _literal(String char) => switch (r'^$\.*+?()[]{}|/'.contains(char)) {
    true => '\\$char',
    false => char,
  };

  /// A range endpoint, written for inside square brackets.
  String _classAtom(String text) => switch (text) {
    r'\b' => r'\x08',
    '-' || ']' || '[' || '^' || r'\' => '\\$text',
    _ => text,
  };
}
