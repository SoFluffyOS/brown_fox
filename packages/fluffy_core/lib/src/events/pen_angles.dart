import 'dart:math' as math;

/// The two ways a pen's lean is reported, as the Pointer Events spec
/// converts between them: `tiltX` and `tiltY` in whole degrees, and the
/// altitude and azimuth angles in radians.
abstract final class PenAngles {
  static const double _quarter = math.pi / 2;
  static const double _full = 2 * math.pi;
  static const double _radians = math.pi / 180;

  /// The altitude (from the surface, `pi / 2` for upright) and the azimuth
  /// (clockwise from the surface's x axis) of a pen leaning by [tiltX] and
  /// [tiltY] degrees.
  static (double altitude, double azimuth) toSpherical(int tiltX, int tiltY) {
    if (tiltX == 0 && tiltY == 0) return (_quarter, 0);
    final x = tiltX * _radians;
    final y = tiltY * _radians;
    final flat = tiltX.abs() == 90 || tiltY.abs() == 90;
    final azimuth = switch ((tiltX, tiltY)) {
      (0, > 0) => _quarter,
      (0, _) => 3 * _quarter,
      (< 0, 0) => math.pi,
      (_, 0) => 0.0,
      _ when flat => 0.0,
      _ => _positive(math.atan2(math.tan(y), math.tan(x))),
    };
    final altitude = switch ((tiltX, tiltY)) {
      _ when flat => 0.0,
      (0, _) => _quarter - y.abs(),
      (_, 0) => _quarter - x.abs(),
      _ => math.atan(
        1 / math.sqrt(math.pow(math.tan(x), 2) + math.pow(math.tan(y), 2)),
      ),
    };
    return (altitude, azimuth);
  }

  /// The tilts, in whole degrees, of a pen at [altitude] and [azimuth].
  static (int tiltX, int tiltY) toTilt(double altitude, double azimuth) {
    if (altitude == 0) return _lying(azimuth);
    final lean = switch (altitude > _quarter) {
      true => math.tan(altitude - _quarter),
      false => math.tan(altitude),
    };
    final x = math.atan(math.cos(azimuth) / lean);
    final y = math.atan(math.sin(azimuth) / lean);
    return ((x * 180 / math.pi).round(), (y * 180 / math.pi).round());
  }

  /// A pen flat on the surface leans fully along the direction it points.
  static (int, int) _lying(double azimuth) {
    if (azimuth == 0 || azimuth == _full) return (90, 0);
    if (azimuth == _quarter) return (0, 90);
    if (azimuth == math.pi) return (-90, 0);
    if (azimuth == 3 * _quarter) return (0, -90);
    if (azimuth > 0 && azimuth < _quarter) return (90, 90);
    if (azimuth > _quarter && azimuth < math.pi) return (-90, 90);
    if (azimuth > math.pi && azimuth < 3 * _quarter) return (-90, -90);
    if (azimuth > 3 * _quarter && azimuth < _full) return (90, -90);
    return (0, 0);
  }

  static double _positive(double angle) => switch (angle < 0) {
    true => angle + _full,
    false => angle,
  };
}
