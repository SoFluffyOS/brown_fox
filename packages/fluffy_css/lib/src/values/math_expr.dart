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
    double viewportHeight,
  );

  /// The value against a percentage [basis]; leaves must be resolved.
  double evaluate(double basis);

  /// Whether a percentage appears anywhere in the expression.
  bool get hasPercent;
}

/// `percent% + px + em + rem + vw + vh` as a leaf.
final class MathLinear extends MathExpr {
  const MathLinear({
    this.percent = 0,
    this.px = 0,
    this.em = 0,
    this.rem = 0,
    this.vw = 0,
    this.vh = 0,
  });

  final double percent;
  final double px;
  final double em;
  final double rem;
  final double vw;
  final double vh;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight,
  ) => MathLinear(
    percent: percent,
    px:
        px +
        em * fontSize +
        rem * rootFontSize +
        vw * viewportWidth / 100 +
        vh * viewportHeight / 100,
  );

  @override
  double evaluate(double basis) => percent * basis / 100 + px;

  @override
  bool get hasPercent => percent != 0;

  @override
  String toString() => '$percent%+${px}px';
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
    double viewportHeight,
  ) => MathSum(
    first.resolved(fontSize, rootFontSize, viewportWidth, viewportHeight),
    second.resolved(fontSize, rootFontSize, viewportWidth, viewportHeight),
    sign,
  );

  @override
  double evaluate(double basis) =>
      first.evaluate(basis) + sign * second.evaluate(basis);

  @override
  bool get hasPercent => first.hasPercent || second.hasPercent;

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
    double viewportHeight,
  ) => MathScale(
    inner.resolved(fontSize, rootFontSize, viewportWidth, viewportHeight),
    factor,
  );

  @override
  double evaluate(double basis) => inner.evaluate(basis) * factor;

  @override
  bool get hasPercent => inner.hasPercent;

  @override
  String toString() => '($inner * $factor)';
}

/// `min(...)`, `max(...)` or `clamp(low, value, high)`.
final class MathFunction extends MathExpr {
  const MathFunction(this.name, this.arguments);

  /// `min`, `max` or `clamp`.
  final String name;
  final List<MathExpr> arguments;

  @override
  MathExpr resolved(
    double fontSize,
    double rootFontSize,
    double viewportWidth,
    double viewportHeight,
  ) => MathFunction(name, [
    for (final argument in arguments)
      argument.resolved(fontSize, rootFontSize, viewportWidth, viewportHeight),
  ]);

  @override
  double evaluate(double basis) {
    final values = [for (final argument in arguments) argument.evaluate(basis)];
    return switch (name) {
      'min' => values.reduce(math.min),
      'max' => values.reduce(math.max),
      _ => math.max(values[0], math.min(values[1], values[2])),
    };
  }

  @override
  bool get hasPercent => arguments.any((argument) => argument.hasPercent);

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
}
