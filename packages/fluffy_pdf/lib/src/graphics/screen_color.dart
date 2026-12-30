import 'dart:math' as math;
import 'dart:typed_data';

/// Turns measured colors into those of a screen.
abstract final class ScreenColor {
  /// The light of red, green and blue that makes the color ([x], [y], [z]),
  /// measured under the white that profiles use, D50.
  static (double, double, double) lightOf(double x, double y, double z) => (
    3.1338561 * x - 1.6168667 * y - 0.4906146 * z,
    -0.9787684 * x + 1.9161415 * y + 0.0334540 * z,
    0.0719453 * x - 0.2289914 * y + 1.4052427 * z,
  );

  static double _inverse(double t) {
    if (t >= 6 / 29) return t * t * t;
    return 108 / 841 * (t - 4 / 29);
  }

  static (double, double, double) lightOfLab(double l, double a, double b) {
    final y = (l + 16) / 116;
    return lightOf(
      0.9642 * _inverse(y + a / 500),
      _inverse(y),
      0.8249 * _inverse(y - b / 200),
    );
  }

  /// The value of sRGB for [light], both from 0 to 1.
  static double encode(double light) {
    if (!(light > 0)) return 0;
    if (light >= 1) return 1;
    if (light <= 0.0031308) return 12.92 * light;
    return 1.055 * math.pow(light, 1 / 2.4) - 0.055;
  }

  static const int _steps = 8192;

  static final Uint8List _bytes = Uint8List.fromList([
    for (var i = 0; i <= _steps; i++) (encode(i / _steps) * 255).round(),
  ]);

  /// Like [encode], as a byte.
  static int byteOf(double light) {
    if (!(light > 0)) return 0;
    if (light >= 1) return 255;
    return _bytes[(light * _steps + 0.5).toInt()];
  }

  /// Moves the colors in the columns of [matrix], measured under [white], to
  /// the white that profiles use.
  static List<double> adapt(List<double> matrix, List<double> white) {
    const toCone = [
      0.8951, 0.2664, -0.1614, //
      -0.7502, 1.7135, 0.0367,
      0.0389, -0.0685, 1.0296,
    ];
    const fromCone = [
      0.9869929, -0.1470543, 0.1599627, //
      0.4323053, 0.5183603, 0.0492912,
      -0.0085287, 0.0400428, 0.9684867,
    ];
    const paper = [0.9642, 1.0, 0.8249];
    double cone(List<double> color, int row) =>
        toCone[row * 3] * color[0] +
        toCone[row * 3 + 1] * color[1] +
        toCone[row * 3 + 2] * color[2];
    final gains = [
      for (var row = 0; row < 3; row++)
        switch (cone(white, row)) {
          0 => 1.0,
          final own => cone(paper, row) / own,
        },
    ];
    final out = List.filled(9, 0.0);
    for (var column = 0; column < 3; column++) {
      final color = [
        matrix[column],
        matrix[column + 3],
        matrix[column + 6],
      ];
      final seen = [
        for (var row = 0; row < 3; row++) cone(color, row) * gains[row],
      ];
      for (var row = 0; row < 3; row++) {
        out[row * 3 + column] =
            fromCone[row * 3] * seen[0] +
            fromCone[row * 3 + 1] * seen[1] +
            fromCone[row * 3 + 2] * seen[2];
      }
    }
    return out;
  }
}
