import 'dart:math' as math;

/// CSS timing functions as maps from progress to eased progress.
abstract final class Easing {
  static double linear(double t) => t;

  /// Parses `ease`, `linear`, `cubic-bezier(...)`, `steps(...)` and friends;
  /// an unknown value is `ease`.
  static double Function(double) parse(String text) {
    final lower = text.trim().toLowerCase();
    switch (lower) {
      case 'linear':
        return linear;
      case 'ease':
        return bezier(0.25, 0.1, 0.25, 1);
      case 'ease-in':
        return bezier(0.42, 0, 1, 1);
      case 'ease-out':
        return bezier(0, 0, 0.58, 1);
      case 'ease-in-out':
        return bezier(0.42, 0, 0.58, 1);
      case 'step-start':
        return (t) => t <= 0 ? 0 : 1;
      case 'step-end':
        return (t) => t >= 1 ? 1 : 0;
    }
    if (lower.startsWith('cubic-bezier(') && lower.endsWith(')')) {
      final numbers = lower
          .substring(13, lower.length - 1)
          .split(',')
          .map((part) => double.tryParse(part.trim()))
          .toList();
      if (numbers.length == 4 && numbers.every((n) => n != null)) {
        return bezier(
          numbers[0] ?? 0,
          numbers[1] ?? 0,
          numbers[2] ?? 1,
          numbers[3] ?? 1,
        );
      }
    }
    if (lower.startsWith('steps(') && lower.endsWith(')')) {
      final parts = lower.substring(6, lower.length - 1).split(',');
      final count = int.tryParse(parts.first.trim()) ?? 1;
      final jump = switch (parts.length > 1) {
        true => parts[1].trim(),
        false => 'end',
      };
      return steps(math.max(1, count), jump);
    }
    return bezier(0.25, 0.1, 0.25, 1);
  }

  static double Function(double) steps(int count, String jump) {
    final atStart = jump == 'start' || jump == 'jump-start';
    return (t) {
      if (t <= 0) return 0;
      if (t >= 1) return 1;
      final raw = t * count;
      final stepped = switch (atStart) {
        true => raw.ceil(),
        false => raw.floor(),
      };
      return (stepped / count).clamp(0.0, 1.0);
    };
  }

  /// A cubic Bézier through (0,0) and (1,1) with control points (x1,y1) and
  /// (x2,y2); x is time and y is progress.
  static double Function(double) bezier(
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    double sampleX(double s) =>
        ((1 - 3 * x2 + 3 * x1) * s + (3 * x2 - 6 * x1)) * s * s + 3 * x1 * s;
    double sampleY(double s) =>
        ((1 - 3 * y2 + 3 * y1) * s + (3 * y2 - 6 * y1)) * s * s + 3 * y1 * s;
    double slopeX(double s) =>
        3 * (1 - 3 * x2 + 3 * x1) * s * s + 2 * (3 * x2 - 6 * x1) * s + 3 * x1;
    return (t) {
      if (t <= 0) return 0;
      if (t >= 1) return 1;
      var s = t;
      for (var i = 0; i < 8; i++) {
        final error = sampleX(s) - t;
        if (error.abs() < 1e-6) return sampleY(s);
        final slope = slopeX(s);
        if (slope.abs() < 1e-6) break;
        s -= error / slope;
      }
      var low = 0.0;
      var high = 1.0;
      s = t;
      for (var i = 0; i < 24; i++) {
        final x = sampleX(s);
        if ((x - t).abs() < 1e-6) break;
        if (t > x) {
          low = s;
        } else {
          high = s;
        }
        s = (low + high) / 2;
      }
      return sampleY(s);
    };
  }
}
