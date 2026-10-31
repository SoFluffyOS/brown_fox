import 'package:fluffy_css/fluffy_css.dart';

/// Blends `background-position` and `mask-position` for transitions and
/// animations, layer by layer and axis by axis, as Chrome blends the
/// longhands of each axis.
abstract final class PositionBlend {
  /// The position [t] of the way from [from] to [to] (`null` for none
  /// written, which is `0% 0%`), or `null` when the two do not blend.
  static String? blend(String? from, String? to, double t) {
    final pairs = _pairs(from, to);
    if (pairs == null) return null;
    double mix(double a, double b) => a + (b - a) * t;
    PositionAxis axis(PositionAxis a, PositionAxis b) => (
      percent: mix(a.percent, b.percent),
      px: mix(a.px, b.px),
      hasPercent: a.hasPercent || b.hasPercent,
    );
    return [
      for (final (start, end) in pairs)
        '${PositionValue.write(axis(start.$1, end.$1))} ${PositionValue.write(axis(start.$2, end.$2))}',
    ].join(', ');
  }

  /// The position with the [axis] (`x` or `y`) [t] of the way from [from]
  /// to [to] and the other axis as [other] has it, or `null` when they do
  /// not blend.
  static String? blendAxis(
    String? from,
    String? to,
    double t,
    String axis,
    String? other,
  ) {
    final pairs = _pairs(from, to);
    final held = PositionValue.parse(other ?? to ?? '0% 0%');
    if (pairs == null || held == null) return null;
    double mix(double a, double b) => a + (b - a) * t;
    PositionAxis blended(PositionAxis a, PositionAxis b) => (
      percent: mix(a.percent, b.percent),
      px: mix(a.px, b.px),
      hasPercent: a.hasPercent || b.hasPercent,
    );
    return [
      for (var layer = 0; layer < pairs.length; layer++)
        switch (axis) {
          'x' =>
            '${PositionValue.write(blended(pairs[layer].$1.$1, pairs[layer].$2.$1))} '
                '${PositionValue.write(held[layer % held.length].$2)}',
          _ =>
            '${PositionValue.write(held[layer % held.length].$1)} '
                '${PositionValue.write(blended(pairs[layer].$1.$2, pairs[layer].$2.$2))}',
        },
    ].join(', ');
  }

  /// The layers of both ends side by side, the shorter list repeating until
  /// the two meet, as the lists of a transition do; `null` when one cannot
  /// be read.
  static List<((PositionAxis, PositionAxis), (PositionAxis, PositionAxis))>?
  _pairs(String? from, String? to) {
    final start = PositionValue.parse(from ?? '0% 0%');
    final end = PositionValue.parse(to ?? '0% 0%');
    if (start == null || end == null) return null;
    final count = start.length * end.length ~/ start.length.gcd(end.length);
    return [
      for (var layer = 0; layer < count; layer++)
        (start[layer % start.length], end[layer % end.length]),
    ];
  }

  static bool _same(PositionAxis a, PositionAxis b) =>
      a.percent == b.percent && a.px == b.px;

  /// Which axes of [from] and [to] differ, as `x` and `y`, for the
  /// transitions Chrome starts for each; both when they cannot be read.
  static Set<String> differing(String? from, String? to) {
    final pairs = _pairs(from, to);
    if (pairs == null) return const {'x', 'y'};
    final axes = <String>{};
    for (final (start, end) in pairs) {
      if (!_same(start.$1, end.$1)) axes.add('x');
      if (!_same(start.$2, end.$2)) axes.add('y');
    }
    return axes;
  }
}
