import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';

/// Which colour a gauge's fill takes: a progress bar's accent, or how good
/// a meter's value is against its optimum.
enum GaugeRegion { progress, optimum, suboptimum, evenLessGood }

/// How far a gauge is filled and in which colour.
typedef GaugeFill = ({double fraction, GaugeRegion region});

double? _number(DocumentArena arena, int node, String name) =>
    double.tryParse(arena.attribute(node, arena.atoms.intern(name)) ?? '');

/// The fill of a `<progress>`: its value over its max, empty while it has
/// no value.
abstract final class ProgressGauge {
  static GaugeFill of(DocumentArena arena, int node) {
    final max = switch (_number(arena, node, 'max')) {
      final given? when given > 0 => given,
      _ => 1.0,
    };
    final value = _number(arena, node, 'value') ?? 0;
    return (
      fraction: (value / max).clamp(0, 1).toDouble(),
      region: GaugeRegion.progress,
    );
  }
}

/// The fill of a `<meter>` and how good its value is, by the HTML rules for
/// its low, high and optimum.
abstract final class MeterGauge {
  static GaugeFill of(DocumentArena arena, int node) {
    final min = _number(arena, node, 'min') ?? 0;
    final max = math.max(min, _number(arena, node, 'max') ?? 1);
    double clamped(double value) => value.clamp(min, max).toDouble();
    final value = clamped(_number(arena, node, 'value') ?? 0);
    final low = clamped(_number(arena, node, 'low') ?? min);
    final high = math.max(low, clamped(_number(arena, node, 'high') ?? max));
    final optimum = clamped(_number(arena, node, 'optimum') ?? (min + max) / 2);
    final region = switch (optimum) {
      _ when optimum < low => switch (value) {
        _ when value <= low => GaugeRegion.optimum,
        _ when value <= high => GaugeRegion.suboptimum,
        _ => GaugeRegion.evenLessGood,
      },
      _ when optimum > high => switch (value) {
        _ when value >= high => GaugeRegion.optimum,
        _ when value >= low => GaugeRegion.suboptimum,
        _ => GaugeRegion.evenLessGood,
      },
      _ => switch (value >= low && value <= high) {
        true => GaugeRegion.optimum,
        false => GaugeRegion.suboptimum,
      },
    };
    final span = max - min;
    return (
      fraction: switch (span > 0) {
        true => (value - min) / span,
        false => 0.0,
      },
      region: region,
    );
  }
}
