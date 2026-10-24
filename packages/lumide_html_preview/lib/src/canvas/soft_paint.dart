import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';

/// What the software rasterizer paints with.
sealed class SoftPaint {
  const SoftPaint();
}

/// One `0xAARRGGBB` colour, not premultiplied.
final class SoftSolid extends SoftPaint {
  const SoftSolid(this.argb);

  final int argb;
}

/// A colour per point, asked in the user space of the drawing call.
final class SoftShader extends SoftPaint {
  const SoftShader(this.colorAt);

  /// Takes user-space `x, y` and returns `0xAARRGGBB`, not premultiplied.
  final int Function(double x, double y) colorAt;
}

int _lerpColor(int from, int to, double t) {
  int channel(int shift) {
    final a = (from >> shift) & 0xFF;
    final b = (to >> shift) & 0xFF;
    return (a + (b - a) * t).round().clamp(0, 255);
  }

  return (channel(24) << 24) |
      (channel(16) << 16) |
      (channel(8) << 8) |
      channel(0);
}

int Function(double t) _ramp(List<(double, int)> stops) {
  final ordered = [...stops]..sort((a, b) => a.$1.compareTo(b.$1));
  return (t) {
    if (t <= ordered.first.$1) return ordered.first.$2;
    if (t >= ordered.last.$1) return ordered.last.$2;
    for (var i = 1; i < ordered.length; i++) {
      final (stopOffset, stopColor) = ordered[i];
      if (t > stopOffset) continue;
      final (previousOffset, previousColor) = ordered[i - 1];
      final span = stopOffset - previousOffset;
      if (span <= 0) return stopColor;
      return _lerpColor(previousColor, stopColor, (t - previousOffset) / span);
    }
    return ordered.last.$2;
  };
}

/// The shader of a linear gradient from `(x0, y0)` to `(x1, y1)`.
SoftShader? softLinearGradient(List<double> v, List<(double, int)> stops) {
  if (stops.isEmpty) return null;
  final color = _ramp(stops);
  final dx = v[2] - v[0];
  final dy = v[3] - v[1];
  final lengthSquared = dx * dx + dy * dy;
  return SoftShader((x, y) {
    if (lengthSquared == 0) return color(1);
    return color(((x - v[0]) * dx + (y - v[1]) * dy) / lengthSquared);
  });
}

/// The shader of a two-circle radial gradient `(x0, y0, r0, x1, y1, r1)`.
SoftShader? softRadialGradient(List<double> v, List<(double, int)> stops) {
  if (stops.isEmpty) return null;
  final color = _ramp(stops);
  final cdx = v[3] - v[0];
  final cdy = v[4] - v[1];
  final dr = v[5] - v[2];
  final a = cdx * cdx + cdy * cdy - dr * dr;
  return SoftShader((x, y) {
    final pdx = x - v[0];
    final pdy = y - v[1];
    final b = pdx * cdx + pdy * cdy + v[2] * dr;
    final c = pdx * pdx + pdy * pdy - v[2] * v[2];
    var best = 0.0;
    var found = false;
    void consider(double s) {
      if (v[2] + s * dr < 0) return;
      if (found && s <= best) return;
      best = s;
      found = true;
    }

    final linear = a.abs() < 1e-12;
    if (linear && b.abs() > 1e-12) consider(c / (2 * b));
    final discriminant = b * b - a * c;
    if (!linear && discriminant >= 0) {
      final root = math.sqrt(discriminant);
      consider((b + root) / a);
      consider((b - root) / a);
    }
    if (!found) return 0;
    return color(best);
  });
}

/// The shader of a conic gradient `(startAngle, x, y)`.
SoftShader? softConicGradient(List<double> v, List<(double, int)> stops) {
  if (stops.isEmpty) return null;
  final color = _ramp(stops);
  return SoftShader((x, y) {
    var angle = math.atan2(y - v[2], x - v[1]) - v[0];
    angle %= 2 * math.pi;
    return color(angle / (2 * math.pi));
  });
}

/// A shader that reads [pixels] (premultiplied RGBA, [width] by [height]),
/// optionally repeating, under the pattern [transform].
SoftShader softPattern(
  Uint8List pixels,
  int width,
  int height, {
  required bool repeatX,
  required bool repeatY,
  Affine transform = Affine.identity,
}) {
  final inverse = transform.inverse() ?? Affine.identity;
  return SoftShader((x, y) {
    final (px, py) = inverse.apply(x, y);
    var ix = px.floor();
    var iy = py.floor();
    if (repeatX) ix %= width;
    if (repeatY) iy %= height;
    if (ix < 0 || iy < 0 || ix >= width || iy >= height) return 0;
    final at = (iy * width + ix) * 4;
    final alpha = pixels[at + 3];
    if (alpha == 0) return 0;
    int straight(int value) =>
        math.min(255, (value * 255 + alpha ~/ 2) ~/ alpha);
    return (alpha << 24) |
        (straight(pixels[at]) << 16) |
        (straight(pixels[at + 1]) << 8) |
        straight(pixels[at + 2]);
  });
}
