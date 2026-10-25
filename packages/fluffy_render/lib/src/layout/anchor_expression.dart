import 'package:fluffy_css/fluffy_css.dart';

/// What an [AnchorExpression] needs to be worked out: the anchors it names,
/// the lengths it holds and the basis of its percentages.
abstract interface class AnchorScope {
  /// The fraction along the axis of the inset being resolved, from the
  /// containing block's start edge, at which the anchor named [name] (or the
  /// default anchor for `null`) has [side]; `null` when there is no such
  /// anchor or the side does not belong to the axis.
  double? anchorEdge(String? name, AnchorSide side);

  /// The size of the anchor named [name] (or the default anchor) along
  /// [dimension], or `null` when there is none.
  double? anchorSize(String? name, AnchorDimension dimension);

  /// A plain length in pixels.
  double length(CssValue value);
}

/// The side of an anchor that `anchor()` names.
sealed class AnchorSide {
  const AnchorSide();
}

/// A physical or logical edge, or the centre: `fraction` of the way along
/// the anchor in its axis, 0 at its top or left. [vertical] tells which axis
/// a physical side belongs to; `null` for sides that fit either axis.
final class AnchorFraction extends AnchorSide {
  const AnchorFraction(this.fraction, {this.vertical});

  final double fraction;
  final bool? vertical;
}

/// `inside` and `outside`: the side of the inset itself, or the opposite.
final class AnchorRelative extends AnchorSide {
  const AnchorRelative({required this.outside});

  final bool outside;
}

/// What `anchor-size()` measures.
enum AnchorDimension { width, height, sameAxis }

/// An inset or size written with `anchor()` or `anchor-size()`, maybe inside
/// `calc()`, parsed once per source text.
sealed class AnchorExpression {
  const AnchorExpression();

  /// The value in pixels, or `null` when an anchor it needs is missing and
  /// no fallback was given.
  double? resolve(AnchorScope scope);

  static final Map<String, AnchorExpression?> _parsed = {};

  /// The expression [text] is, or `null` when it is not one.
  static AnchorExpression? parse(String text) {
    if (_parsed.length > 512) _parsed.clear();
    return _parsed.putIfAbsent(text, () => _Parser(text).parse());
  }
}

final class _Length extends AnchorExpression {
  const _Length(this.value);

  final CssValue value;

  @override
  double? resolve(AnchorScope scope) => scope.length(value);
}

final class _Number extends AnchorExpression {
  const _Number(this.value);

  final double value;

  @override
  double? resolve(AnchorScope scope) => value;
}

final class _Anchor extends AnchorExpression {
  const _Anchor(this.name, this.side, this.fallback);

  final String? name;
  final AnchorSide side;
  final AnchorExpression? fallback;

  @override
  double? resolve(AnchorScope scope) =>
      scope.anchorEdge(name, side) ?? fallback?.resolve(scope);
}

final class _AnchorSize extends AnchorExpression {
  const _AnchorSize(this.name, this.dimension, this.fallback);

  final String? name;
  final AnchorDimension dimension;
  final AnchorExpression? fallback;

  @override
  double? resolve(AnchorScope scope) =>
      scope.anchorSize(name, dimension) ?? fallback?.resolve(scope);
}

final class _Sum extends AnchorExpression {
  const _Sum(this.left, this.right, {required this.subtract});

  final AnchorExpression left;
  final AnchorExpression right;
  final bool subtract;

  @override
  double? resolve(AnchorScope scope) {
    final a = left.resolve(scope);
    final b = right.resolve(scope);
    if (a == null || b == null) return null;
    return switch (subtract) {
      true => a - b,
      false => a + b,
    };
  }
}

final class _Product extends AnchorExpression {
  const _Product(this.left, this.right, {required this.divide});

  final AnchorExpression left;
  final AnchorExpression right;
  final bool divide;

  @override
  double? resolve(AnchorScope scope) {
    final a = left.resolve(scope);
    final b = right.resolve(scope);
    if (a == null || b == null) return null;
    if (!divide) return a * b;
    if (b == 0) return null;
    return a / b;
  }
}

/// Reads `anchor()`, `anchor-size()`, lengths, numbers and `calc()` with
/// `+`, `-`, `*` and `/`.
final class _Parser {
  _Parser(this._text);

  final String _text;
  var _index = 0;

  AnchorExpression? parse() {
    final result = _sum();
    _skipSpace();
    if (_index != _text.length) return null;
    return result;
  }

  void _skipSpace() {
    while (_index < _text.length && _text.codeUnitAt(_index) <= 0x20) {
      _index++;
    }
  }

  bool _take(String char) {
    _skipSpace();
    if (_index < _text.length && _text[_index] == char) {
      _index++;
      return true;
    }
    return false;
  }

  AnchorExpression? _sum() {
    var left = _product();
    while (left != null) {
      _skipSpace();
      if (_index >= _text.length) return left;
      final char = _text[_index];
      if (char != '+' && char != '-') return left;
      // A sign needs a space around it in calc(); `-` alone starts a name.
      _index++;
      final right = _product();
      if (right == null) return null;
      left = _Sum(left, right, subtract: char == '-');
    }
    return left;
  }

  AnchorExpression? _product() {
    var left = _term();
    while (left != null) {
      _skipSpace();
      if (_index >= _text.length) return left;
      final char = _text[_index];
      if (char != '*' && char != '/') return left;
      _index++;
      final right = _term();
      if (right == null) return null;
      left = _Product(left, right, divide: char == '/');
    }
    return left;
  }

  AnchorExpression? _term() {
    _skipSpace();
    if (_take('(')) {
      final inner = _sum();
      if (!_take(')')) return null;
      return inner;
    }
    final word = _word();
    if (word.isEmpty) return null;
    final lower = word.toLowerCase();
    if (_take('(')) {
      switch (lower) {
        case 'calc':
          final inner = _sum();
          if (!_take(')')) return null;
          return inner;
        case 'anchor':
          return _anchor();
        case 'anchor-size':
          return _anchorSize();
        default:
          return null;
      }
    }
    if (ValueParser.length(lower) case final length?) {
      if (length.math != null) return null;
      return _Length(length);
    }
    final number = double.tryParse(lower);
    if (number != null) return _Number(number);
    return null;
  }

  /// A run of characters up to a space, bracket, comma or operator; a
  /// leading sign belongs to a number.
  String _word() {
    _skipSpace();
    final start = _index;
    while (_index < _text.length) {
      final char = _text[_index];
      final ends =
          char == '(' ||
          char == ')' ||
          char == ',' ||
          char == '*' ||
          char == '/' ||
          char.codeUnitAt(0) <= 0x20;
      final sign = (char == '+' || char == '-') && _index > start;
      // `-` inside a name or unit such as `--tip` or `span-all` stays.
      final splits =
          sign && !_isNameChar(_text.codeUnitAt(_index - 1), char == '-');
      if (ends || splits) break;
      _index++;
    }
    return _text.substring(start, _index);
  }

  static bool _isNameChar(int previous, bool dash) =>
      dash &&
      ((previous >= 0x61 && previous <= 0x7A) ||
          (previous >= 0x41 && previous <= 0x5A) ||
          previous == 0x2D ||
          previous == 0x5F);

  /// `anchor([<name>] <side>[, <fallback>])`, after the bracket.
  AnchorExpression? _anchor() {
    String? name;
    AnchorSide? side;
    while (true) {
      _skipSpace();
      if (_index >= _text.length) return null;
      final char = _text[_index];
      if (char == ',' || char == ')') break;
      final word = _word();
      if (word.isEmpty) return null;
      if (word.startsWith('--')) {
        name = word;
        continue;
      }
      side = _side(word.toLowerCase());
      if (side == null) return null;
    }
    final found = side;
    if (found == null) return null;
    final fallback = _fallback();
    if (fallback == _invalid) return null;
    return _Anchor(name, found, fallback);
  }

  /// `anchor-size([<name>] [<dimension>][, <fallback>])`, after the
  /// bracket.
  AnchorExpression? _anchorSize() {
    String? name;
    var dimension = AnchorDimension.sameAxis;
    while (true) {
      _skipSpace();
      if (_index >= _text.length) return null;
      final char = _text[_index];
      if (char == ',' || char == ')') break;
      final word = _word();
      if (word.isEmpty) return null;
      if (word.startsWith('--')) {
        name = word;
        continue;
      }
      dimension = switch (word.toLowerCase()) {
        'width' || 'inline' || 'self-inline' => AnchorDimension.width,
        'height' || 'block' || 'self-block' => AnchorDimension.height,
        _ => AnchorDimension.sameAxis,
      };
    }
    final fallback = _fallback();
    if (fallback == _invalid) return null;
    return _AnchorSize(name, dimension, fallback);
  }

  static const AnchorExpression _invalid = _Number(double.nan);

  /// The fallback after a comma and the closing bracket; `null` without
  /// one, [_invalid] when it does not parse.
  AnchorExpression? _fallback() {
    if (_take(')')) return null;
    if (!_take(',')) return _invalid;
    final fallback = _sum();
    if (fallback == null || !_take(')')) return _invalid;
    return fallback;
  }

  static AnchorSide? _side(String word) {
    if (word.endsWith('%')) {
      final percent = double.tryParse(word.substring(0, word.length - 1));
      if (percent == null) return null;
      return AnchorFraction(percent / 100);
    }
    return switch (word) {
      'top' => const AnchorFraction(0, vertical: true),
      'bottom' => const AnchorFraction(1, vertical: true),
      'left' => const AnchorFraction(0, vertical: false),
      'right' => const AnchorFraction(1, vertical: false),
      'start' || 'self-start' => const AnchorFraction(0),
      'end' || 'self-end' => const AnchorFraction(1),
      'center' => const AnchorFraction(0.5),
      'inside' => const AnchorRelative(outside: false),
      'outside' => const AnchorRelative(outside: true),
      _ => null,
    };
  }
}
