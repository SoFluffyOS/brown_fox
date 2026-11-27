import 'dart:math' as math;

import 'package:fluffy_css/src/values/css_color.dart';
import 'package:fluffy_css/src/values/css_value.dart';
import 'package:fluffy_css/src/values/math_expr.dart';
import 'package:fluffy_css/src/values/math_fold.dart';
import 'package:fluffy_css/src/values/system_colors.dart';

/// Parses single value tokens: lengths, numbers, colors and `calc()`.
abstract final class ValueParser {
  static final RegExp _dimension = RegExp(
    r'^([+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?)([a-zA-Z%]*)$',
  );

  /// Splits [raw] on top-level whitespace and commas, keeping function calls
  /// whole and `/` and `,` as their own tokens.
  static List<String> tokens(String raw) {
    final result = <String>[];
    final current = StringBuffer();
    var depth = 0;
    String? quote;
    void flush() {
      if (current.isEmpty) return;
      result.add(current.toString());
      current.clear();
    }

    for (var index = 0; index < raw.length; index++) {
      final char = raw[index];
      if (quote != null) {
        current.write(char);
        // A backslash escapes the character after it, a quote mark too.
        if (char == r'\' && index + 1 < raw.length) {
          index++;
          current.write(raw[index]);
          continue;
        }
        if (char != quote) continue;
        quote = null;
        // Strings written together, as minified sheets write them
        // (`"a""b"`), are values of their own.
        if (depth == 0) flush();
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
          current.write(char);
        case '(':
          depth++;
          current.write(char);
        case ')':
          depth--;
          current.write(char);
          // Minified sheets write `calc(1px)calc(2px)` with no space; a
          // function that closes straight into the next value is a token.
          final next = switch (index + 1 < raw.length) {
            true => raw.codeUnitAt(index + 1),
            false => 0x20,
          };
          final startsValue =
              next == 0x28 ||
              (next >= 0x30 && next <= 0x39) ||
              next == 0x2E ||
              (next >= 0x61 && next <= 0x7A) ||
              (next >= 0x41 && next <= 0x5A);
          if (depth == 0 && startsValue) flush();
        case ' ' || '\t' || '\n' || '\r' || '\f':
          if (depth > 0) {
            current.write(' ');
            continue;
          }
          flush();
        case ',' || '/':
          if (depth > 0) {
            current.write(char);
            continue;
          }
          flush();
          result.add(char);
        default:
          current.write(char);
      }
    }
    flush();
    return result;
  }

  /// A length, percentage or `calc()`, or `null`. Unitless zero is a length.
  static CssValue? length(String token) {
    final text = token.trim().toLowerCase();
    if (text.startsWith('calc(') && text.endsWith(')')) {
      return _calc(text.substring(5, text.length - 1));
    }
    if (_isMathFunction(text)) return _calc(text);
    final match = _dimension.firstMatch(text);
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '');
    if (value == null) return null;
    final unit = match.group(2) ?? '';
    return _dimensionValue(value, unit, allowBare: value == 0);
  }

  /// A bare number, or `null`. A `calc()` of plain numbers counts.
  static CssValue? number(String token) {
    final text = token.trim();
    final lower = text.toLowerCase();
    if (MathFold.startsMath(lower)) {
      final result = MathFold.evaluate(lower);
      if (result == null || result.unit.isNotEmpty) return null;
      return CssValue.number(_finite(result.value));
    }
    final match = _dimension.firstMatch(text);
    if (match == null || (match.group(2) ?? '').isNotEmpty) return null;
    final value = double.tryParse(match.group(1) ?? '');
    if (value == null) return null;
    return CssValue.number(value);
  }

  /// A number out of a math function: `NaN` is no size, so it is 0, and
  /// infinity is the largest number a style keeps.
  static double _finite(double value) {
    if (value.isNaN) return 0;
    return value.clamp(-_largest, _largest);
  }

  /// A color, including `currentcolor`, or `null`.
  static CssValue? color(String token) {
    final text = token.trim().toLowerCase();
    if (text == 'currentcolor') return CssValue.currentColor;
    if (SystemColors.named(text) case final system?) return system;
    if (text.startsWith('light-dark(') && text.endsWith(')')) {
      return _lightDark(text.substring(11, text.length - 1));
    }
    // A mix with `currentcolor` waits for the element's color.
    final mixesCurrent =
        text.startsWith('color-mix(') &&
        text.endsWith(')') &&
        text.contains('currentcolor');
    if (mixesCurrent) {
      final mix = CssColor.currentMix(text.substring(10, text.length - 1));
      if (mix == null) return null;
      return CssValue(
        ValueKind.currentMix,
        number: mix.$2.toDouble(),
        px: mix.$1,
      );
    }
    final argb = CssColor.parse(text);
    if (argb == null) return null;
    return CssValue.color(argb);
  }

  /// `light-dark(<color>, <color>)`: the color for a light scheme and the one
  /// for a dark scheme.
  static CssValue? _lightDark(String inner) {
    final arguments = CssColor.topLevelArguments(inner);
    if (arguments.length != 2) return null;
    final light = CssColor.parse(arguments[0]);
    final dark = CssColor.parse(arguments[1]);
    if (light == null || dark == null) return null;
    return CssValue.schemeColor(light, dark);
  }

  static CssValue? _dimensionValue(
    double value,
    String unit, {
    required bool allowBare,
  }) {
    if (unit.isEmpty) {
      return switch (allowBare) {
        true => const CssValue.px(0),
        false => null,
      };
    }
    final (lane, times, over, under) = _units[unit] ?? _noUnit;
    final scaled = value * times / over / under;
    return switch (lane) {
      _Lane.px => CssValue.px(scaled),
      _Lane.percent => CssValue.percent(scaled),
      _Lane.em => CssValue(ValueKind.length, em: scaled),
      _Lane.rem => CssValue(ValueKind.length, rem: scaled),
      _Lane.ex => CssValue(ValueKind.length, ex: scaled),
      _Lane.ch => CssValue(ValueKind.length, ch: scaled),
      _Lane.vw => CssValue(ValueKind.length, vw: scaled),
      _Lane.vh => CssValue(ValueKind.length, vh: scaled),
      _Lane.cqw => CssValue(ValueKind.length, cqw: scaled),
      _Lane.cqh => CssValue(ValueKind.length, cqh: scaled),
      _Lane.lh => CssValue(ValueKind.length, math: MathLinear(lh: scaled)),
      _Lane.rlh => CssValue(ValueKind.length, math: MathLinear(rlh: scaled)),
      _Lane.viewportMin || _Lane.viewportMax => CssValue(
        ValueKind.length,
        math: MathFunction(
          switch (lane) {
            _Lane.viewportMin => 'min',
            _ => 'max',
          },
          [MathLinear(vw: scaled), MathLinear(vh: scaled)],
        ),
      ),
      _Lane.containerMin || _Lane.containerMax => CssValue(
        ValueKind.length,
        math: MathFunction(
          switch (lane) {
            _Lane.containerMin => 'min',
            _ => 'max',
          },
          [MathLinear(cqw: scaled), MathLinear(cqh: scaled)],
        ),
      ),
      _ => null,
    };
  }

  static const (int, double, double, double) _noUnit = (_Lane.none, 1, 1, 1);

  /// Each unit's lane and the number a value in it is multiplied by and
  /// then divided by twice to land there.
  static const Map<String, (int, double, double, double)> _units = {
    'px': (_Lane.px, 1, 1, 1),
    '%': (_Lane.percent, 1, 1, 1),
    'em': (_Lane.em, 1, 1, 1),
    'rem': (_Lane.rem, 1, 1, 1),
    // The x-height of the element's first font, measured as it is styled.
    'ex': (_Lane.ex, 1, 1, 1),
    // The advance of `0` in the element's font, measured as it is styled.
    'ch': (_Lane.ch, 1, 1, 1),
    'vw': (_Lane.vw, 1, 1, 1),
    'vi': (_Lane.vw, 1, 1, 1),
    'svw': (_Lane.vw, 1, 1, 1),
    'lvw': (_Lane.vw, 1, 1, 1),
    'dvw': (_Lane.vw, 1, 1, 1),
    'svi': (_Lane.vw, 1, 1, 1),
    'lvi': (_Lane.vw, 1, 1, 1),
    'dvi': (_Lane.vw, 1, 1, 1),
    'vh': (_Lane.vh, 1, 1, 1),
    'vb': (_Lane.vh, 1, 1, 1),
    'svh': (_Lane.vh, 1, 1, 1),
    'lvh': (_Lane.vh, 1, 1, 1),
    'dvh': (_Lane.vh, 1, 1, 1),
    'svb': (_Lane.vh, 1, 1, 1),
    'lvb': (_Lane.vh, 1, 1, 1),
    'dvb': (_Lane.vh, 1, 1, 1),
    'vmin': (_Lane.viewportMin, 1, 1, 1),
    'svmin': (_Lane.viewportMin, 1, 1, 1),
    'lvmin': (_Lane.viewportMin, 1, 1, 1),
    'dvmin': (_Lane.viewportMin, 1, 1, 1),
    'vmax': (_Lane.viewportMax, 1, 1, 1),
    'svmax': (_Lane.viewportMax, 1, 1, 1),
    'lvmax': (_Lane.viewportMax, 1, 1, 1),
    'dvmax': (_Lane.viewportMax, 1, 1, 1),
    'cqw': (_Lane.cqw, 1, 1, 1),
    'cqi': (_Lane.cqw, 1, 1, 1),
    'cqh': (_Lane.cqh, 1, 1, 1),
    'cqb': (_Lane.cqh, 1, 1, 1),
    'cqmin': (_Lane.containerMin, 1, 1, 1),
    'cqmax': (_Lane.containerMax, 1, 1, 1),
    // Line heights are known once the element's is: kept as expressions
    // the cascade resolves.
    'lh': (_Lane.lh, 1, 1, 1),
    'rlh': (_Lane.rlh, 1, 1, 1),
    // A cap height without the font: the cap height of the default
    // sans-serif font.
    'cap': (_Lane.em, 0.7, 1, 1),
    'rcap': (_Lane.rem, 0.7, 1, 1),
    'ic': (_Lane.em, 1, 1, 1),
    'ric': (_Lane.rem, 1, 1, 1),
    'rex': (_Lane.rem, 0.528, 1, 1),
    'rch': (_Lane.rem, defaultChEms, 1, 1),
    'q': (_Lane.px, 96, 2.54, 40),
    'pt': (_Lane.px, 4, 3, 1),
    'pc': (_Lane.px, 16, 1, 1),
    'in': (_Lane.px, 96, 1, 1),
    'cm': (_Lane.px, 96, 2.54, 1),
    'mm': (_Lane.px, 96, 25.4, 1),
  };

  static bool _isMathFunction(String text) =>
      text.endsWith(')') && MathFold.startsMath(text);

  /// The largest length browsers keep; `infinity` in a `calc()` clamps here.
  static const double _largest = 33554400;

  static double _clampPx(double px) {
    if (px.isNaN) return 0;
    return px.clamp(-_largest, _largest);
  }

  static CssValue? _calc(String expression) {
    final parser = _CalcParser(expression);
    final result = parser.parse();
    if (result == null || result.isScalar) return null;
    if (result.expr case final expr?) {
      return CssValue(ValueKind.length, math: expr);
    }
    return CssValue(
      ValueKind.length,
      percent: result.percent,
      px: _clampPx(result.px),
      em: result.em,
      rem: result.rem,
      vw: result.vw,
      vh: result.vh,
      cqw: result.cqw,
      cqh: result.cqh,
      ch: result.ch,
    );
  }
}

final class _Linear {
  const _Linear({
    this.scalar = 0,
    this.isScalar = false,
    this.percent = 0,
    this.px = 0,
    this.em = 0,
    this.rem = 0,
    this.vw = 0,
    this.vh = 0,
    this.cqw = 0,
    this.cqh = 0,
    this.ch = 0,
    this.expr,
  });

  /// Set when the value is not linear, because a `min()`, `max()` or
  /// `clamp()` is in it.
  final MathExpr? expr;

  MathExpr get asExpression =>
      expr ??
      MathLinear(
        percent: percent,
        px: px,
        em: em,
        rem: rem,
        vw: vw,
        vh: vh,
        cqw: cqw,
        cqh: cqh,
        ch: ch,
      );

  final double scalar;
  final bool isScalar;

  /// Whether the length is a number of pixels, known without an element.
  bool get isPlainPx =>
      !isScalar &&
      expr == null &&
      percent == 0 &&
      em == 0 &&
      rem == 0 &&
      vw == 0 &&
      vh == 0 &&
      cqw == 0 &&
      cqh == 0 &&
      ch == 0;
  final double percent;
  final double px;
  final double em;
  final double rem;
  final double vw;
  final double vh;
  final double cqw;
  final double cqh;
  final double ch;

  _Linear scaled(double factor) => switch (expr) {
    final inner? => _Linear(expr: MathScale(inner, factor)),
    null => _scaledLinear(factor),
  };

  _Linear _scaledLinear(double factor) => _Linear(
    percent: percent * factor,
    px: px * factor,
    em: em * factor,
    rem: rem * factor,
    vw: vw * factor,
    vh: vh * factor,
    cqw: cqw * factor,
    cqh: cqh * factor,
    ch: ch * factor,
  );

  _Linear plus(_Linear other, double sign) {
    if (expr == null && other.expr == null) return _plusLinear(other, sign);
    return _Linear(expr: MathSum(asExpression, other.asExpression, sign));
  }

  _Linear _plusLinear(_Linear other, double sign) => _Linear(
    percent: percent + other.percent * sign,
    px: px + other.px * sign,
    em: em + other.em * sign,
    rem: rem + other.rem * sign,
    vw: vw + other.vw * sign,
    vh: vh + other.vh * sign,
    cqw: cqw + other.cqw * sign,
    cqh: cqh + other.cqh * sign,
    ch: ch + other.ch * sign,
  );
}

/// Recursive descent over `+ - * /`, parentheses, nested `calc()`, numbers
/// and dimensions. Products of two lengths are rejected.
final class _CalcParser {
  _CalcParser(String text) : _text = text.toLowerCase();

  final String _text;
  var _index = 0;
  var _failed = false;

  _Linear? parse() {
    final result = _sum();
    _skipSpace();
    if (_failed || _index != _text.length) return null;
    return result;
  }

  _Linear _sum() {
    var left = _product();
    while (true) {
      _skipSpace();
      if (_index >= _text.length) return left;
      final operator = _text[_index];
      if (operator != '+' && operator != '-') return left;
      // Only a sign set apart by spaces is an operator: `calc(1+2)` is not
      // a value.
      final spaced =
          _isSpace(_text[_index - 1]) &&
          _index + 1 < _text.length &&
          _isSpace(_text[_index + 1]);
      if (!spaced) {
        _failed = true;
        return left;
      }
      _index++;
      final right = _product();
      if (left.isScalar != right.isScalar) {
        _failed = true;
        return left;
      }
      final sign = switch (operator) {
        '+' => 1.0,
        _ => -1.0,
      };
      left = switch (left.isScalar) {
        true => _Linear(
          isScalar: true,
          scalar: left.scalar + right.scalar * sign,
        ),
        false => left.plus(right, sign),
      };
    }
  }

  _Linear _product() {
    var left = _factor();
    while (true) {
      _skipSpace();
      if (_index >= _text.length) return left;
      final operator = _text[_index];
      if (operator != '*' && operator != '/') return left;
      _index++;
      final right = _factor();
      left = _combine(left, right, operator);
    }
  }

  _Linear _combine(_Linear left, _Linear right, String operator) {
    if (operator == '*') {
      if (left.isScalar && right.isScalar) {
        return _Linear(isScalar: true, scalar: left.scalar * right.scalar);
      }
      if (left.isScalar) return right.scaled(left.scalar);
      if (right.isScalar) return left.scaled(right.scalar);
      _failed = true;
      return left;
    }
    // Dividing by zero is infinity (or NaN for zero over zero), which a
    // property clamps as it clamps calc(infinity * 1px).
    if (!right.isScalar) {
      _failed = true;
      return left;
    }
    if (left.isScalar) {
      return _Linear(isScalar: true, scalar: left.scalar / right.scalar);
    }
    return left.scaled(1 / right.scalar);
  }

  _Linear _factor() {
    _skipSpace();
    if (_index >= _text.length) {
      _failed = true;
      return const _Linear();
    }
    if (_text[_index] == '(') {
      _index++;
      final inner = _sum();
      _skipSpace();
      if (_index >= _text.length || _text[_index] != ')') {
        _failed = true;
        return inner;
      }
      _index++;
      return inner;
    }
    if (_text.startsWith('calc(', _index)) {
      _index += 4;
      return _factor();
    }
    if (_known() case final result?) return result;
    for (final name in const ['min', 'max', 'clamp']) {
      if (_text.startsWith('$name(', _index)) {
        _index += name.length;
        return _function(name);
      }
    }
    for (final name in const ['abs', 'sign', 'round', 'mod', 'rem']) {
      if (_text.startsWith('$name(', _index)) {
        _index += name.length;
        return _stepped(name);
      }
    }
    if (_constant() case final value?) {
      return _Linear(isScalar: true, scalar: value);
    }
    return _dimension();
  }

  static const Set<String> _worked = {
    'sin',
    'cos',
    'tan',
    'asin',
    'acos',
    'atan',
    'atan2',
    'pow',
    'sqrt',
    'hypot',
    'log',
    'exp',
    'min',
    'max',
    'clamp',
  };

  /// A math function at the cursor whose arguments are all known now, such
  /// as `pow(2, 3)`, `hypot(3px, 4px)` or `max(1, 2)`: its value as a number
  /// or a length in pixels. A `min()` of lengths that wait for a layout is
  /// left to [_function].
  _Linear? _known() {
    final start = _index;
    var end = start;
    while (end < _text.length) {
      final unit = _text.codeUnitAt(end);
      final isLetter = unit >= 0x61 && unit <= 0x7A;
      final isDigit = unit >= 0x30 && unit <= 0x39;
      if (!isLetter && !isDigit) break;
      end++;
    }
    if (end >= _text.length || _text[end] != '(') return null;
    if (!_worked.contains(_text.substring(start, end))) return null;
    var depth = 0;
    var close = end;
    for (; close < _text.length; close++) {
      if (_text[close] == '(') depth++;
      if (_text[close] == ')') depth--;
      if (depth == 0) break;
    }
    if (close >= _text.length) return null;
    final result = MathFold.evaluate(_text.substring(start, close + 1));
    if (result == null) return null;
    final isLength = result.unit == 'px';
    final isNumber = result.unit.isEmpty;
    if (!isLength && !isNumber) return null;
    _index = close + 1;
    return switch (isNumber) {
      true => _Linear(isScalar: true, scalar: result.value),
      false => _Linear(px: ValueParser._clampPx(result.value)),
    };
  }

  static const Map<String, double> _constants = {
    'pi': math.pi,
    'e': math.e,
    'infinity': double.infinity,
    '-infinity': double.negativeInfinity,
    'nan': double.nan,
  };

  /// `pi`, `e`, `infinity`, `-infinity` or `nan` at the cursor.
  double? _constant() {
    for (final MapEntry(key: name, value: value) in _constants.entries) {
      if (!_text.startsWith(name, _index)) continue;
      final end = _index + name.length;
      final unit = switch (end < _text.length) {
        true => _text.codeUnitAt(end),
        false => 0x20,
      };
      final continues =
          (unit >= 0x61 && unit <= 0x7A) || unit == 0x2D || unit == 0x28;
      if (continues) continue;
      _index = end;
      return value;
    }
    return null;
  }

  static const Set<String> _roundings = {'nearest', 'up', 'down', 'to-zero'};

  /// `abs()`, `sign()`, `round()`, `mod()` and `rem()`. Arguments known
  /// now are worked out at once; ones that wait for a percentage basis or
  /// font size become a [MathFunction].
  _Linear _stepped(String name) {
    _index++;
    var rounding = 'nearest';
    if (name == 'round') {
      _skipSpace();
      for (final strategy in _roundings) {
        if (!_text.startsWith('$strategy,', _index) &&
            !_text.startsWith('$strategy ,', _index)) {
          continue;
        }
        rounding = strategy;
        _index = _text.indexOf(',', _index) + 1;
        break;
      }
    }
    final arguments = <_Linear>[];
    while (true) {
      arguments.add(_sum());
      _skipSpace();
      if (_index >= _text.length) {
        _failed = true;
        return const _Linear();
      }
      final next = _text[_index++];
      if (next == ')') break;
      if (next != ',') {
        _failed = true;
        return const _Linear();
      }
    }
    final count = switch (name) {
      'abs' || 'sign' => arguments.length == 1,
      'round' => arguments.length == 1 || arguments.length == 2,
      _ => arguments.length == 2,
    };
    final scalars = arguments.where((argument) => argument.isScalar).length;
    final sameType = scalars == 0 || scalars == arguments.length;
    if (!count || !sameType) {
      _failed = true;
      return const _Linear();
    }
    final isScalar = scalars > 0;
    if (!isScalar && name == 'round' && arguments.length == 1) {
      _failed = true;
      return const _Linear();
    }
    final known = [
      for (final argument in arguments)
        switch (argument) {
          _ when argument.isScalar => argument.scalar,
          _ when argument.isPlainPx => argument.px,
          _ => null,
        },
    ];
    if (!known.contains(null)) {
      final values = [for (final value in known) value ?? 0];
      final result = MathFunction.step(name, rounding, values);
      if (isScalar || name == 'sign') {
        return _Linear(isScalar: true, scalar: result);
      }
      return _Linear(px: result);
    }
    if (name == 'sign') {
      _failed = true;
      return const _Linear();
    }
    final label = switch (name) {
      'round' => 'round-$rounding',
      _ => name,
    };
    return _Linear(
      expr: MathFunction(label, [
        for (final argument in arguments) argument.asExpression,
      ]),
    );
  }

  _Linear _function(String name) {
    _index++;
    final arguments = <MathExpr>[];
    while (true) {
      final argument = _sum();
      if (argument.isScalar) _failed = true;
      arguments.add(argument.asExpression);
      _skipSpace();
      if (_index >= _text.length) {
        _failed = true;
        break;
      }
      final next = _text[_index++];
      if (next == ')') break;
      if (next != ',') {
        _failed = true;
        break;
      }
    }
    final valid = switch (name) {
      'clamp' => arguments.length == 3,
      _ => arguments.isNotEmpty,
    };
    if (!valid) _failed = true;
    return _Linear(expr: MathFunction(name, arguments));
  }

  _Linear _dimension() {
    final start = _index;
    while (_index < _text.length) {
      final unit = _text.codeUnitAt(_index);
      final isDigit = unit >= 0x30 && unit <= 0x39;
      final isNumberChar = isDigit || unit == 0x2E || unit == 0x25;
      final isSign = (unit == 0x2B || unit == 0x2D) && _index == start;
      final isLetter = (unit >= 0x61 && unit <= 0x7A) && _index > start;
      if (!isNumberChar && !isSign && !isLetter) break;
      _index++;
    }
    final token = _text.substring(start, _index);
    final isBareNumber = double.tryParse(token) != null;
    final value = switch (isBareNumber) {
      true => null,
      false => ValueParser.length(token),
    };
    if (value != null && value.kind == ValueKind.length) {
      if (value.math case final expression?) {
        return _Linear(expr: expression);
      }
      return _Linear(
        percent: value.percent,
        px: value.px,
        // A math expression takes `ex` as the default font's.
        em: value.em + value.ex * defaultExEms,
        rem: value.rem,
        vw: value.vw,
        vh: value.vh,
        cqw: value.cqw,
        cqh: value.cqh,
        ch: value.ch,
      );
    }
    final number = double.tryParse(token);
    if (number == null) {
      _failed = true;
      return const _Linear();
    }
    return _Linear(isScalar: true, scalar: number);
  }

  void _skipSpace() {
    while (_index < _text.length && _isSpace(_text[_index])) {
      _index++;
    }
  }

  /// Whether [char] is white space, which a page may break a long `calc()`
  /// over lines with.
  static bool _isSpace(String char) => switch (char) {
    ' ' || '\t' || '\n' || '\r' || '\f' => true,
    _ => false,
  };
}

/// Where a dimension's value lands in a [CssValue].
abstract final class _Lane {
  static const int none = 0;
  static const int px = 1;
  static const int percent = 2;
  static const int em = 3;
  static const int rem = 4;
  static const int ex = 5;
  static const int ch = 6;
  static const int vw = 7;
  static const int vh = 8;
  static const int cqw = 9;
  static const int cqh = 10;
  static const int lh = 11;
  static const int rlh = 12;
  static const int viewportMin = 13;
  static const int viewportMax = 14;
  static const int containerMin = 15;
  static const int containerMax = 16;
}
