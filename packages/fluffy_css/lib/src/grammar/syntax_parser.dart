import 'package:fluffy_css/src/grammar/syntax_node.dart';

/// Reads a value definition written as the CSS specifications write it.
final class SyntaxParser {
  SyntaxParser._(this._text);

  final String _text;
  var _index = 0;

  /// The tree of [definition].
  static SyntaxNode parse(String definition) {
    final parser = SyntaxParser._(definition);
    final node = parser._choice();
    parser._space();
    if (parser._index != definition.length) {
      throw FormatException('Unread definition', definition, parser._index);
    }
    return node;
  }

  void _space() {
    while (_index < _text.length && _text[_index] == ' ') {
      _index++;
    }
  }

  bool _at(String text) {
    _space();
    return _text.startsWith(text, _index);
  }

  SyntaxNode _choice() {
    final items = [_anyOf()];
    while (_at('|') && !_text.startsWith('||', _index)) {
      _index++;
      items.add(_anyOf());
    }
    return switch (items.length) {
      1 => items.single,
      _ => ChoiceNode(items),
    };
  }

  SyntaxNode _anyOf() {
    final items = [_allOf()];
    while (_at('||')) {
      _index += 2;
      items.add(_allOf());
    }
    return switch (items.length) {
      1 => items.single,
      _ => AnyOrderNode(items, all: false),
    };
  }

  SyntaxNode _allOf() {
    final items = [_sequence()];
    while (_at('&&')) {
      _index += 2;
      items.add(_sequence());
    }
    return switch (items.length) {
      1 => items.single,
      _ => AnyOrderNode(items, all: true),
    };
  }

  SyntaxNode _sequence() {
    final items = <SyntaxNode>[];
    while (true) {
      _space();
      if (_index >= _text.length) break;
      final char = _text[_index];
      if (char == ']' || char == ')' || char == '|' || char == '&') break;
      items.add(_term());
    }
    return switch (items.length) {
      1 => items.single,
      _ => SequenceNode(items),
    };
  }

  SyntaxNode _term() {
    var node = _atom();
    while (true) {
      if (_index >= _text.length) return node;
      final char = _text[_index];
      switch (char) {
        case '?':
          _index++;
          node = RepeatNode(node, 0, 1);
        case '*':
          _index++;
          node = RepeatNode(node, 0, _unbounded);
        case '+':
          _index++;
          node = RepeatNode(node, 1, _unbounded);
        case '#':
          _index++;
          final (min, max) = _range(1, _unbounded);
          node = RepeatNode(node, min, max, commas: true);
        case '{':
          final (min, max) = _range(1, 1);
          node = RepeatNode(node, min, max);
        default:
          return node;
      }
    }
  }

  static const int _unbounded = 1 << 20;

  /// `{n}`, `{n,m}` or `{n,}` if there is one, else the defaults.
  (int, int) _range(int min, int max) {
    if (_index >= _text.length || _text[_index] != '{') return (min, max);
    final close = _text.indexOf('}', _index);
    final body = _text.substring(_index + 1, close);
    _index = close + 1;
    final parts = body.split(',');
    final low = int.parse(parts.first);
    return switch (parts.length) {
      1 => (low, low),
      _ when parts[1].isEmpty => (low, _unbounded),
      _ => (low, int.parse(parts[1])),
    };
  }

  SyntaxNode _atom() {
    _space();
    final char = _text[_index];
    if (char == '[') {
      _index++;
      final inner = _choice();
      _space();
      _expect(']');
      return inner;
    }
    if (char == '<') return _type();
    if (char == ',' || char == '/') {
      _index++;
      return DelimiterNode(char);
    }
    final start = _index;
    while (_index < _text.length && _isWordChar(_text.codeUnitAt(_index))) {
      _index++;
    }
    if (start == _index) {
      throw FormatException('Unread definition', _text, _index);
    }
    final word = _text.substring(start, _index);
    if (_index < _text.length && _text[_index] == '(') {
      _index++;
      final inner = switch (_at(')')) {
        true => const SequenceNode([]),
        false => _choice(),
      };
      _space();
      _expect(')');
      return FunctionNode(word.toLowerCase(), inner);
    }
    return KeywordNode(word);
  }

  SyntaxNode _type() {
    final close = _text.indexOf('>', _index);
    final body = _text.substring(_index + 1, close);
    _index = close + 1;
    if (body.startsWith("'")) {
      return PropertyNode(body.substring(1, body.length - 1));
    }
    final bracket = body.indexOf('[');
    if (bracket < 0) return TypeNode(body);
    final name = body.substring(0, bracket).trim();
    final comma = body.indexOf(',', bracket);
    final low = double.parse(body.substring(bracket + 1, comma));
    final highText = body.substring(comma + 1, body.indexOf(']', comma)).trim();
    final high = switch (highText) {
      'inf' => double.infinity,
      _ => double.parse(highText),
    };
    return TypeNode(name, min: low, max: high);
  }

  void _expect(String char) {
    if (_index >= _text.length || _text[_index] != char) {
      throw FormatException('Expected $char', _text, _index);
    }
    _index++;
  }

  static bool _isWordChar(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x2D ||
      unit == 0x5F;
}
