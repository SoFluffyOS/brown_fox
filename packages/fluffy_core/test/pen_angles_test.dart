import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('an upright pen is at the altitude of a right angle', () {
    expect(PenAngles.toSpherical(0, 0), (math.pi / 2, 0.0));
    expect(PenAngles.toTilt(math.pi / 2, 0), (0, 0));
  });

  test('tilts give the altitude and azimuth headless Chrome reports', () {
    final (altitude, azimuth) = PenAngles.toSpherical(20, -30);
    expect(altitude, closeTo(0.9719114296335162, 1e-12));
    expect(azimuth, closeTo(5.27487271085787, 1e-12));
    expect(PenAngles.toSpherical(-30, 0).$2, math.pi);
    expect(PenAngles.toSpherical(0, -60).$2, 3 * math.pi / 2);
    expect(PenAngles.toSpherical(90, 0), (0.0, 0.0));
    expect(PenAngles.toSpherical(-90, -90), (0.0, 0.0));
  });

  test('angles give the tilts headless Chrome reports', () {
    expect(PenAngles.toTilt(0.5, 1), (45, 57));
    expect(PenAngles.toTilt(1, 3.5), (-31, -13));
    expect(PenAngles.toTilt(0.9, -1), (23, -34));
    expect(PenAngles.toTilt(0, 0), (90, 0));
    expect(PenAngles.toTilt(0, math.pi), (-90, 0));
    expect(PenAngles.toTilt(0, 4), (-90, -90));
    expect(PenAngles.toTilt(2, 1), (50, 61));
  });
}
