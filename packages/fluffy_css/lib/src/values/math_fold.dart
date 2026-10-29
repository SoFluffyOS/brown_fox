import 'dart:math' as math;

/// A math function written the way Chrome writes a specified value: terms
/// of the same unit added up, absolute units in pixels, the units in
/// alphabetical order with `%` first, and a `min()`, `max()` or `clamp()`
/// whose arguments share one unit worked out. Whatever cannot be worked out
/// without a layout, such as `min(10px, 5%)`, keeps its arguments, each
/// folded the same way.
abstract final class MathFold {
  static const Set<String> _functions = {
    'calc',
    'min',
    'max',
    'clamp',
    'abs',
    'sign',
    'round',
    'mod',
    'rem',
    'hypot',
    'sqrt',
    'pow',
    'exp',
    'log',
    'sin',
    'cos',
    'tan',
    'asin',
    'acos',
    'atan',
    'atan2',
  };

  /// Whether [name] opens a math function this folds.
  static bool folds(String name) => _functions.contains(name.toLowerCase());

  /// The text of `name(inner)` after folding, or `null` when it holds
  /// something this does not read, which is then written as it was.
  static String? fold(String name, String inner) {
    final parser = _Parser(inner);
    final value = parser.function(name.toLowerCase());
    if (value == null || !parser.atEnd) return null;
    return value.write(top: true);
  }

  /// The number and unit `call` works out to, such as `min(1, 2)` or
  /// `sin(90deg)`, or `null` when it is no math function, holds a term that
  /// waits for a layout, or mixes types. Lengths come out in `px`, angles in
  /// `deg` and times in `s`; a plain number has no unit; a percentage keeps
  /// `%`. This is how a property that takes a number checks a math function
  /// as the type CSS Values 4 gives it.
  static ({double value, String unit})? evaluate(String call) {
    final text = call.trim();
    final open = text.indexOf('(');
    if (open <= 0 || !text.endsWith(')')) return null;
    final name = text.substring(0, open).toLowerCase();
    if (!folds(name)) return null;
    final parser = _Parser(text.substring(open + 1, text.length - 1));
    final sum = parser.function(name);
    if (sum == null || !parser.atEnd) return null;
    final unit = sum.single;
    if (unit == null) return null;
    return (value: sum.only, unit: unit);
  }

  /// Whether [text] starts with a math function this evaluates.
  static bool startsMath(String text) {
    final open = text.indexOf('(');
    if (open <= 0) return false;
    return folds(text.substring(0, open).trim());
  }
}

/// A sum of terms by unit, plus terms that cannot be worked out.
final class _Sum {
  _Sum.number(double number) : units = {'': number}, opaque = const [];

  _Sum.unit(String unit, double number)
    : units = {unit: number},
      opaque = const [];

  _Sum._(this.units, this.opaque);

  final Map<String, double> units;

  /// Terms such as `min(1px, 2%)` with the number they are multiplied by.
  final List<({double scale, String text})> opaque;

  bool get isNumber =>
      units.length == 1 && units.containsKey('') && opaque.isEmpty;

  /// The one unit every term has, or `null` for a mix or a leftover term.
  String? get single {
    if (opaque.isNotEmpty || units.length != 1) return null;
    return units.keys.single;
  }

  double get only => units.values.single;

  _Sum plus(_Sum other, double sign) {
    final merged = {...units};
    for (final MapEntry(:key, :value) in other.units.entries) {
      merged[key] = (merged[key] ?? 0) + sign * value;
    }
    return _Sum._(merged, [
      ...opaque,
      for (final term in other.opaque)
        (scale: sign * term.scale, text: term.text),
    ]);
  }

  _Sum times(double factor) => _Sum._(
    {for (final MapEntry(:key, :value) in units.entries) key: value * factor},
    [
      for (final term in opaque) (scale: term.scale * factor, text: term.text),
    ],
  );

  /// The sum as a function argument, or as the whole value when [top].
  String write({bool top = false}) {
    if (!top) return _terms();
    final terms = _terms();
    final soleFunction =
        units.isEmpty && opaque.length == 1 && opaque.single.scale == 1;
    if (soleFunction) return terms;
    return 'calc($terms)';
  }

  String _terms() {
    final out = StringBuffer();
    var first = true;
    void put(String body, bool negative) {
      if (first) {
        out.write(switch (negative) {
          true => '-$body',
          false => body,
        });
      } else {
        out.write(switch (negative) {
          true => ' - $body',
          false => ' + $body',
        });
      }
      first = false;
    }

    final keys = units.keys.toList()..sort(_compareUnits);
    for (final unit in keys) {
      final number = units[unit] ?? 0;
      if (number.isNaN || number.isInfinite) {
        final word = switch (number.isNaN) {
          true => 'NaN',
          false => 'infinity',
        };
        final body = switch (unit.isEmpty) {
          true => word,
          false => '$word * 1$unit',
        };
        put(body, number < 0);
        continue;
      }
      final negative = number < 0;
      put('${_shortest(number.abs())}$unit', negative);
    }
    for (final term in opaque) {
      final negative = term.scale < 0;
      final scale = term.scale.abs();
      final body = switch (scale == 1) {
        true => term.text,
        false => '${_shortest(scale)} * ${term.text}',
      };
      put(body, negative);
    }
    return out.toString();
  }

  static int _compareUnits(String a, String b) => a.compareTo(b);
}

String _shortest(double number) {
  if (number == number.truncateToDouble() && number.abs() < 1e15) {
    return number.toInt().toString();
  }
  final text = number.toStringAsPrecision(6);
  if (text.contains('e')) return number.toString();
  var end = text.length;
  while (end > 0 && text.codeUnitAt(end - 1) == 0x30) {
    end--;
  }
  if (end > 0 && text.codeUnitAt(end - 1) == 0x2E) end--;
  return text.substring(0, end);
}

/// Reads the inside of a math function into a [_Sum]; `null` means it holds
/// something it does not understand.
final class _Parser {
  _Parser(this.text);

  final String text;
  var _index = 0;

  bool get atEnd {
    _space();
    return _index >= text.length;
  }

  void _space() {
    while (_index < text.length && ' \t\r\n\f'.contains(text[_index])) {
      _index++;
    }
  }

  /// The value of `name(` text `)` where the text is what [text] holds.
  _Sum? function(String name) {
    final args = _arguments(topLevel: true);
    if (args == null) return null;
    return _apply(name, args);
  }

  List<_Sum>? _arguments({bool topLevel = false}) {
    final args = <_Sum>[];
    while (true) {
      _space();
      if (_index >= text.length) break;
      if (text[_index] == ')' && !topLevel) break;
      final keyword = _keywordArgument();
      if (keyword != null) {
        args.add(keyword);
      } else {
        final value = _sum();
        if (value == null) return null;
        args.add(value);
      }
      _space();
      if (_index < text.length && text[_index] == ',') {
        _index++;
        continue;
      }
      break;
    }
    return args;
  }

  static final _none = _Sum.unit('none', 0);

  /// `none`, which `clamp()` takes for a bound it leaves out, and the
  /// rounding strategies of `round()`.
  _Sum? _keywordArgument() {
    _space();
    final match = RegExp(
      r'(none|up|down|to-zero|nearest)(?=\s*[,)]|\s*$)',
      caseSensitive: false,
    ).matchAsPrefix(text, _index);
    if (match == null) return null;
    _index = match.end;
    final word = (match.group(1) ?? '').toLowerCase();
    return switch (word) {
      'none' => _none,
      _ => _Sum.unit('keyword:$word', 0),
    };
  }

  _Sum? _sum() {
    var left = _product();
    if (left == null) return null;
    while (true) {
      _space();
      if (_index >= text.length) return left;
      final sign = text[_index];
      if (sign != '+' && sign != '-') return left;
      // Only a sign set apart by spaces is an operator.
      final spaced =
          _index > 0 &&
          ' \t\r\n'.contains(text[_index - 1]) &&
          _index + 1 < text.length &&
          ' \t\r\n'.contains(text[_index + 1]);
      if (!spaced) return null;
      _index++;
      final right = _product();
      if (right == null || left == null) return null;
      left = _addable(left, right, sign == '+' ? 1.0 : -1.0);
      if (left == null) return null;
    }
  }

  /// [left] plus [sign] times [right] when both are numbers or both are
  /// dimensions.
  static _Sum? _addable(_Sum left, _Sum right, double sign) {
    final bothNumbers =
        left.units.containsKey('') == right.units.containsKey('');
    if (!bothNumbers) return null;
    return left.plus(right, sign);
  }

  _Sum? _product() {
    var left = _factor();
    if (left == null) return null;
    while (true) {
      _space();
      if (_index >= text.length) return left;
      final operator = text[_index];
      if (operator != '*' && operator != '/') return left;
      _index++;
      final right = _factor();
      if (right == null || left == null) return null;
      if (operator == '*') {
        if (right.isNumber) {
          left = left.times(right.only);
        } else if (left.isNumber) {
          left = right.times(left.only);
        } else {
          return null;
        }
      } else {
        if (!right.isNumber) return null;
        left = left.times(1 / right.only);
      }
    }
  }

  static const Map<String, (String, double)> _absolute = {
    'cm': ('px', 96 / 2.54),
    'mm': ('px', 96 / 25.4),
    'q': ('px', 96 / 101.6),
    'in': ('px', 96),
    'pt': ('px', 96 / 72),
    'pc': ('px', 16),
    'ms': ('s', 0.001),
    'turn': ('deg', 360),
    'grad': ('deg', 0.9),
    'rad': ('deg', 180 / math.pi),
  };

  static final RegExp _numberStart = RegExp(
    r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?',
  );

  _Sum? _factor() {
    _space();
    if (_index >= text.length) return null;
    final char = text[_index];
    if (char == '(') {
      _index++;
      final inner = _sum();
      _space();
      if (inner == null || _index >= text.length || text[_index] != ')') {
        return null;
      }
      _index++;
      return inner;
    }
    final number = _numberStart.matchAsPrefix(text, _index);
    if (number != null) {
      _index = number.end;
      final value = double.tryParse(number.group(0) ?? '');
      if (value == null) return null;
      if (_index < text.length && text[_index] == '%') {
        _index++;
        return _Sum.unit('%', value);
      }
      final unit = RegExp(r'[a-zA-Z]+').matchAsPrefix(text, _index);
      if (unit == null) return _Sum.number(value);
      _index = unit.end;
      final lower = (unit.group(0) ?? '').toLowerCase();
      if (_absolute[lower] case (final base, final factor)) {
        return _Sum.unit(base, value * factor);
      }
      return _Sum.unit(lower, value);
    }
    final word = RegExp(r'-?[a-zA-Z][a-zA-Z0-9-]*').matchAsPrefix(text, _index);
    if (word == null) return null;
    _index = word.end;
    final name = (word.group(0) ?? '').toLowerCase();
    if (_index < text.length && text[_index] == '(') {
      if (!MathFold.folds(name)) return null;
      _index++;
      final args = _arguments();
      _space();
      if (args == null || _index >= text.length || text[_index] != ')') {
        return null;
      }
      _index++;
      return _apply(name, args);
    }
    return switch (name) {
      'pi' => _Sum.number(math.pi),
      'e' => _Sum.number(math.e),
      'infinity' => _Sum.number(double.infinity),
      '-infinity' => _Sum.number(double.negativeInfinity),
      'nan' => _Sum.number(double.nan),
      _ => null,
    };
  }

  /// Units whose sizes are known without a layout, so that arguments in
  /// them can be compared; an `em` or a `vw` is not worked out.
  static const Set<String> _comparable = {'', 'px', 's', 'deg'};

  _Sum? _apply(String name, List<_Sum> args) {
    if (args.isEmpty) return null;
    switch (name) {
      case 'calc':
        if (args.length != 1) return null;
        return args.single;
      case 'min' || 'max':
        return _extreme(name, args);
      case 'clamp':
        if (args.length != 3) return null;
        return _clamp(args);
      case 'abs':
        if (args.length != 1) return null;
        final value = args.single;
        if (value.single == null) return null;
        return _Sum.unit(value.single ?? '', value.only.abs());
      case 'sign':
        if (args.length != 1) return null;
        final value = args.single;
        if (value.single == null) return null;
        return _Sum.number(value.only.sign);
      case 'round':
        return _round(args);
      case 'mod' || 'rem':
        if (args.length != 2) return null;
        final [dividend, divisor] = args;
        final unit = dividend.single;
        if (unit == null || divisor.single != unit) return null;
        final a = dividend.only;
        final b = divisor.only;
        final result = switch (name) {
          'rem' => a.remainder(b),
          _ => a - b * (a / b).floorToDouble(),
        };
        return _Sum.unit(unit, result);
      case 'hypot':
        final unit = args.first.single;
        if (unit == null || args.any((arg) => arg.single != unit)) return null;
        var total = 0.0;
        for (final arg in args) {
          total += arg.only * arg.only;
        }
        return _Sum.unit(unit, math.sqrt(total));
      case 'sqrt' || 'exp':
        if (args.length != 1 || !args.single.isNumber) return null;
        final value = args.single.only;
        return _Sum.number(switch (name) {
          'sqrt' => math.sqrt(value),
          _ => math.exp(value),
        });
      case 'sin' || 'cos' || 'tan':
        if (args.length != 1) return null;
        final degrees = _degrees(args.single);
        if (degrees == null) return null;
        return _Sum.number(_trigonometry(name, degrees));
      case 'asin' || 'acos' || 'atan':
        if (args.length != 1 || !args.single.isNumber) return null;
        final value = args.single.only;
        final radians = switch (name) {
          'asin' => math.asin(value),
          'acos' => math.acos(value),
          _ => math.atan(value),
        };
        return _Sum.unit('deg', radians * 180 / math.pi);
      case 'atan2':
        if (args.length != 2) return null;
        final unit = args.first.single;
        final sameUnit =
            unit != null && args.every((arg) => arg.single == unit);
        if (!sameUnit || !_comparable.contains(unit)) return null;
        final radians = math.atan2(args[0].only, args[1].only);
        return _Sum.unit('deg', radians * 180 / math.pi);
      case 'pow':
        if (args.length != 2 || !args.every((arg) => arg.isNumber)) return null;
        return _Sum.number(math.pow(args[0].only, args[1].only).toDouble());
      case 'log':
        if (args.isEmpty || args.length > 2) return null;
        if (!args.every((arg) => arg.isNumber)) return null;
        final value = math.log(args[0].only);
        if (args.length == 1) return _Sum.number(value);
        return _Sum.number(value / math.log(args[1].only));
    }
    return null;
  }

  /// A number of radians, or an angle, as degrees.
  static double? _degrees(_Sum value) {
    if (value.isNumber) return value.only * 180 / math.pi;
    if (value.single == 'deg') return value.only;
    return null;
  }

  /// Sine, cosine or tangent of an angle in degrees, exact at the quarter
  /// turns where working in radians leaves a rounding error behind.
  static double _trigonometry(String name, double degrees) {
    if (degrees.isNaN || degrees.isInfinite) return double.nan;
    final turn = degrees % 360;
    final quarters = turn / 90;
    final onQuarter = quarters == quarters.truncateToDouble();
    if (onQuarter) {
      final quarter = quarters.round() % 4;
      const sines = [0.0, 1.0, 0.0, -1.0];
      const cosines = [1.0, 0.0, -1.0, 0.0];
      final sine = sines[quarter];
      final cosine = cosines[quarter];
      return switch (name) {
        'sin' => sine,
        'cos' => cosine,
        _ when cosine == 0 => sine * double.infinity,
        _ => 0.0,
      };
    }
    final radians = degrees * math.pi / 180;
    return switch (name) {
      'sin' => math.sin(radians),
      'cos' => math.cos(radians),
      _ => math.tan(radians),
    };
  }

  _Sum? _round(List<_Sum> args) {
    var strategy = 'nearest';
    var rest = args;
    final named = args.first.single;
    if (named != null && named.startsWith('keyword:')) {
      strategy = named.substring(8);
      rest = args.sublist(1);
    }
    if (rest.isEmpty || rest.length > 2) return null;
    final value = rest.first;
    final unit = value.single;
    if (unit == null) return null;
    var step = 1.0;
    if (rest.length >= 2) {
      final interval = rest[1];
      if (interval.single != unit) return null;
      step = interval.only;
    } else if (unit != '') {
      return null;
    }
    if (step == 0) return _Sum.unit(unit, double.nan);
    final ratio = value.only / step;
    final rounded = switch (strategy) {
      'up' => ratio.ceilToDouble(),
      'down' => ratio.floorToDouble(),
      'to-zero' => ratio.truncateToDouble(),
      _ => (ratio + 0.5).floorToDouble(),
    };
    return _Sum.unit(unit, rounded * step);
  }

  _Sum? _extreme(String name, List<_Sum> args) {
    final unit = args.first.single;
    final comparable =
        unit != null &&
        _comparable.contains(unit) &&
        args.every((arg) => arg.single == unit);
    if (comparable) {
      final numbers = [for (final arg in args) arg.only];
      var result = numbers.first;
      for (final number in numbers.skip(1)) {
        result = switch (name) {
          'min' => math.min(result, number),
          _ => math.max(result, number),
        };
      }
      return _Sum.unit(unit, result);
    }
    final written = [for (final arg in args) arg.write()].join(', ');
    return _Sum._(const {}, [(scale: 1, text: '$name($written)')]);
  }

  _Sum? _clamp(List<_Sum> args) {
    final [low, value, high] = args;
    final lowOpen = identical(low, _none);
    final highOpen = identical(high, _none);
    final bounds = [
      if (!lowOpen) low,
      value,
      if (!highOpen) high,
    ];
    final unit = value.single;
    final comparable =
        unit != null &&
        _comparable.contains(unit) &&
        bounds.every((arg) => arg.single == unit);
    if (comparable) {
      var result = value.only;
      if (!highOpen) result = math.min(result, high.only);
      if (!lowOpen) result = math.max(result, low.only);
      return _Sum.unit(unit, result);
    }
    String part(_Sum arg, bool open) => switch (open) {
      true => 'none',
      false => arg.write(),
    };
    final written = [
      part(low, lowOpen),
      part(value, false),
      part(high, highOpen),
    ].join(', ');
    return _Sum._(const {}, [(scale: 1, text: 'clamp($written)')]);
  }
}
