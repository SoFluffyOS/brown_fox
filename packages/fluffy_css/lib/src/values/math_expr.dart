import 'dart:math' as math;

/// A CSS math expression that is not a plain linear length: `min()`,
/// `max()`, `clamp()` and sums or products around them. Leaves are linear
/// lengths with a coefficient per unit.
sealed class MathExpr {
  const MathExpr();

  /// This expression with font-relative and viewport units turned into
  /// pixels; only percentages stay open.
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight, {
    double containerWidth = 0,
    double containerHeight = 0,
  });

  /// The value against a percentage [basis]; leaves must be resolved.
  double evaluate(double basis);

  /// Whether a percentage appears anywhere in the expression.
  bool get hasPercent;

  /// Whether a container query unit appears anywhere in the expression.
  bool get usesContainerUnits;
}

/// `percent% + px + em + rem + vw + vh + cqw + cqh` as a leaf.
final class MathLinear extends MathExpr {
  const MathLinear({
    this.percent = 0,
    this.px = 0,
    this.em = 0,
    this.rem = 0,
    this.vw = 0,
    this.vh = 0,
    this.cqw = 0,
    this.cqh = 0,
  });

  final double percent;
  final double px;
  final double em;
  final double rem;
  final double vw;
  final double vh;
  final double cqw;
  final double cqh;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight, {
    double containerWidth = 0,
    double containerHeight = 0,
  }) => MathLinear(
    percent: percent,
    px:
        px +
        em * fontSize +
        rem * rootFontSize +
        vw * viewportWidth / 100 +
        vh * viewportHeight / 100 +
        cqw * containerWidth / 100 +
        cqh * containerHeight / 100,
  );

  @override
  bool get usesContainerUnits => cqw != 0 || cqh != 0;

  @override
  double evaluate(double basis) => percent * basis / 100 + px;

  @override
  bool get hasPercent => percent != 0;

  @override
  String toString() => '$percent%+${px}px+${cqw}cqw+${cqh}cqh';
}

/// `first + sign * second`.
final class MathSum extends MathExpr {
  const MathSum(this.first, this.second, this.sign);

  final MathExpr first;
  final MathExpr second;
  final double sign;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight, {
    double containerWidth = 0,
    double containerHeight = 0,
  }) => MathSum(
    first.resolved(
      fontSize,
      rootFontSize,
      viewportWidth,
      viewportHeight,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
    ),
    second.resolved(
      fontSize,
      rootFontSize,
      viewportWidth,
      viewportHeight,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
    ),
    sign,
  );

  @override
  double evaluate(double basis) =>
      first.evaluate(basis) + sign * second.evaluate(basis);

  @override
  bool get hasPercent => first.hasPercent || second.hasPercent;

  @override
  bool get usesContainerUnits =>
      first.usesContainerUnits || second.usesContainerUnits;

  @override
  String toString() => '($first ${sign > 0 ? '+' : '-'} $second)';
}

/// `inner * factor`.
final class MathScale extends MathExpr {
  const MathScale(this.inner, this.factor);

  final MathExpr inner;
  final double factor;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight, {
    double containerWidth = 0,
    double containerHeight = 0,
  }) => MathScale(
    inner.resolved(
      fontSize,
      rootFontSize,
      viewportWidth,
      viewportHeight,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
    ),
    factor,
  );

  @override
  double evaluate(double basis) => inner.evaluate(basis) * factor;

  @override
  bool get hasPercent => inner.hasPercent;

  @override
  bool get usesContainerUnits => inner.usesContainerUnits;

  @override
  String toString() => '($inner * $factor)';
}

/// `min(...)`, `max(...)`, `clamp(low, value, high)`, or a stepped value
/// function: `abs()`, `mod()`, `rem()`, or `round-nearest()` and the other
/// rounding strategies of `round()`.
final class MathFunction extends MathExpr {
  const MathFunction(this.name, this.arguments);

  /// `min`, `max`, `clamp`, `abs`, `mod`, `rem` or `round-<strategy>`.
  final String name;
  final List<MathExpr> arguments;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight, {
    double containerWidth = 0,
    double containerHeight = 0,
  }) => MathFunction(name, [
    for (final argument in arguments)
      argument.resolved(
        fontSize,
        rootFontSize,
        viewportWidth,
        viewportHeight,
        containerWidth: containerWidth,
        containerHeight: containerHeight,
      ),
  ]);

  @override
  double evaluate(double basis) {
    final values = [for (final argument in arguments) argument.evaluate(basis)];
    return switch (name) {
      'min' => values.reduce(math.min),
      'max' => values.reduce(math.max),
      'clamp' => math.max(values[0], math.min(values[1], values[2])),
      'abs' || 'mod' || 'rem' => step(name, 'nearest', values),
      _ => step('round', name.substring(6), values),
    };
  }

  /// `abs()`, `sign()`, `round()` with its [rounding], `mod()` and `rem()`
  /// of [values].
  static double step(String name, String rounding, List<double> values) {
    final value = values[0];
    final interval = switch (values.length > 1) {
      true => values[1],
      false => 1.0,
    };
    switch (name) {
      case 'abs':
        return value.abs();
      case 'sign':
        return value.sign;
      case 'mod':
        if (interval == 0) return double.nan;
        return value - interval * (value / interval).floorToDouble();
      case 'rem':
        if (interval == 0) return double.nan;
        return value.remainder(interval);
    }
    if (interval == 0) return double.nan;
    final steps = value / interval;
    final whole = switch (rounding) {
      'up' => steps.ceilToDouble(),
      'down' => steps.floorToDouble(),
      'to-zero' => steps.truncateToDouble(),
      _ => (steps + 0.5).floorToDouble(),
    };
    return whole * interval;
  }

  @override
  bool get hasPercent => arguments.any((argument) => argument.hasPercent);

  @override
  bool get usesContainerUnits =>
      arguments.any((argument) => argument.usesContainerUnits);

  @override
  String toString() => '$name(${arguments.join(', ')})';
}

/// Resolved expressions that still wait for a percentage basis, shared by
/// every element that computed to the same one so a style stays a handful
/// of numbers.
abstract final class MathRegistry {
  static final List<MathExpr> _items = [];
  static final Map<String, int> _ids = {};

  /// Marks the pixel lane of a length whose value is a registered
  /// expression; the percent lane then holds the id.
  static const double marker = -1.0e300;

  /// The id of [expression], registering it on first use.
  static int register(MathExpr expression) {
    final key = expression.toString();
    final existing = _ids[key];
    if (existing != null) return existing;
    _items.add(expression);
    return _ids[key] = _items.length - 1;
  }

  /// The registered expression [id] against [basis].
  static double evaluate(int id, double basis) => _items[id].evaluate(basis);

  /// The registered expression [id] as `calc()` writes a percentage and a
  /// length, as `getComputedStyle` gives it, or `null` for one that is
  /// more than that.
  static String? text(int id) {
    final linear = _linear(_items[id]);
    if (linear == null) return null;
    final (percent, px) = linear;
    String number(double value) => switch (value == value.truncate()) {
      true => value.truncate().toString(),
      false => value.toString(),
    };
    if (px == 0) return 'calc(${number(percent)}%)';
    if (percent == 0) return 'calc(${number(px)}px)';
    final sign = switch (px < 0) {
      true => '-',
      false => '+',
    };
    return 'calc(${number(percent)}% $sign ${number(px.abs())}px)';
  }

  static (double, double)? _linear(MathExpr expression) {
    switch (expression) {
      case MathLinear(:final percent, :final px, :final cqw, :final cqh):
        if (cqw != 0 || cqh != 0) return null;
        return (percent, px);
      case MathSum(:final first, :final second, :final sign):
        final left = _linear(first);
        final right = _linear(second);
        if (left == null || right == null) return null;
        return (left.$1 + sign * right.$1, left.$2 + sign * right.$2);
      default:
        return null;
    }
  }
}
