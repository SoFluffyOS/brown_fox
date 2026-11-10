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
    double? chWidth,
    double? lineHeight,
    double? rootLineHeight,
  });

  /// The value against a percentage [basis]; leaves must be resolved.
  double evaluate(double basis);

  /// Whether a percentage appears anywhere in the expression.
  bool get hasPercent;

  /// Whether a container query unit appears anywhere in the expression.
  bool get usesContainerUnits;

  /// Whether a `ch` appears anywhere in the expression, which the width of
  /// the element's font resolves.
  bool get usesCh;

  /// Whether an `lh` or `rlh` appears anywhere in the expression, which the
  /// line heights of the element and the root resolve.
  bool get usesLh;
}

/// What `1lh` is taken to be without the element's font: the normal line
/// height, in ems.
const double defaultLineHeightEms = 1.2;

/// What `1ch` is taken to be without the element's font: the advance of
/// `0` in the default sans-serif font, in ems.
const double defaultChEms = 0.556;

/// What `1ex` is taken to be without the element's font: the x-height of
/// the default sans-serif font, in ems.
const double defaultExEms = 0.528;

/// `percent% + px + em + rem + vw + vh + cqw + cqh + ch` as a leaf.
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
    this.ch = 0,
    this.lh = 0,
    this.rlh = 0,
  });

  final double percent;
  final double px;
  final double em;
  final double rem;
  final double vw;
  final double vh;
  final double cqw;
  final double cqh;

  /// How many advances of `0` in the element's font.
  final double ch;

  /// How many line heights of the element and of the root: `lh`, `rlh`.
  final double lh;
  final double rlh;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight, {
    double containerWidth = 0,
    double containerHeight = 0,
    double? chWidth,
    double? lineHeight,
    double? rootLineHeight,
  }) => MathLinear(
    percent: percent,
    px:
        px +
        em * fontSize +
        rem * rootFontSize +
        vw * viewportWidth / 100 +
        vh * viewportHeight / 100 +
        cqw * containerWidth / 100 +
        cqh * containerHeight / 100 +
        ch * (chWidth ?? defaultChEms * fontSize) +
        lh * (lineHeight ?? defaultLineHeightEms * fontSize) +
        rlh * (rootLineHeight ?? defaultLineHeightEms * rootFontSize),
  );

  @override
  bool get usesContainerUnits => cqw != 0 || cqh != 0;

  @override
  bool get usesCh => ch != 0;

  @override
  bool get usesLh => lh != 0 || rlh != 0;

  @override
  double evaluate(double basis) => percent * basis / 100 + px;

  @override
  bool get hasPercent => percent != 0;

  @override
  String toString() => '$percent%+${px}px+${cqw}cqw+${cqh}cqh+${ch}ch';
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
    double? chWidth,
    double? lineHeight,
    double? rootLineHeight,
  }) => MathSum(
    first.resolved(
      fontSize,
      rootFontSize,
      viewportWidth,
      viewportHeight,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
      chWidth: chWidth,
      lineHeight: lineHeight,
      rootLineHeight: rootLineHeight,
    ),
    second.resolved(
      fontSize,
      rootFontSize,
      viewportWidth,
      viewportHeight,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
      chWidth: chWidth,
      lineHeight: lineHeight,
      rootLineHeight: rootLineHeight,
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
  bool get usesCh => first.usesCh || second.usesCh;

  @override
  bool get usesLh => first.usesLh || second.usesLh;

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
    double? chWidth,
    double? lineHeight,
    double? rootLineHeight,
  }) => MathScale(
    inner.resolved(
      fontSize,
      rootFontSize,
      viewportWidth,
      viewportHeight,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
      chWidth: chWidth,
      lineHeight: lineHeight,
      rootLineHeight: rootLineHeight,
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
  bool get usesCh => inner.usesCh;

  @override
  bool get usesLh => inner.usesLh;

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
    double? chWidth,
    double? lineHeight,
    double? rootLineHeight,
  }) => MathFunction(name, [
    for (final argument in arguments)
      argument.resolved(
        fontSize,
        rootFontSize,
        viewportWidth,
        viewportHeight,
        containerWidth: containerWidth,
        containerHeight: containerHeight,
        chWidth: chWidth,
        lineHeight: lineHeight,
        rootLineHeight: rootLineHeight,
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
  bool get usesCh => arguments.any((argument) => argument.usesCh);

  @override
  bool get usesLh => arguments.any((argument) => argument.usesLh);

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
