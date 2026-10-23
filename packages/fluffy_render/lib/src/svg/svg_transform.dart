import 'dart:math' as math;
import 'dart:typed_data';

/// A 2D affine transform `[a c e; b d f; 0 0 1]`.
final class Affine {
  const Affine(this.a, this.b, this.c, this.d, this.e, this.f);

  static const Affine identity = Affine(1, 0, 0, 1, 0, 0);

  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;

  bool get isIdentity =>
      this == identity ||
      (a == 1 && b == 0 && c == 0 && d == 1 && e == 0 && f == 0);

  /// This transform applied after [other]: `this * other`.
  Affine multiply(Affine other) => Affine(
    a * other.a + c * other.b,
    b * other.a + d * other.b,
    a * other.c + c * other.d,
    b * other.c + d * other.d,
    a * other.e + c * other.f + e,
    b * other.e + d * other.f + f,
  );

  (double, double) apply(double x, double y) =>
      (a * x + c * y + e, b * x + d * y + f);

  /// The column-major 4x4 matrix `Canvas.transform` takes.
  Float64List toMatrix4() => Float64List.fromList([
    a,
    b,
    0,
    0,
    c,
    d,
    0,
    0,
    0,
    0,
    1,
    0,
    e,
    f,
    0,
    1,
  ]);

  static Affine translate(double x, double y) => Affine(1, 0, 0, 1, x, y);

  static Affine scale(double x, double y) => Affine(x, 0, 0, y, 0, 0);

  static Affine rotate(double degrees) {
    final radians = degrees * math.pi / 180;
    final cosine = math.cos(radians);
    final sine = math.sin(radians);
    return Affine(cosine, sine, -sine, cosine, 0, 0);
  }

  /// Parses an SVG `transform` attribute or a CSS `transform` value:
  /// `translate()`, `scale()`, `rotate()`, `skewX()`, `skewY()`, `matrix()`
  /// and the CSS axis forms. Unknown functions are skipped.
  static Affine parse(String text) {
    var result = identity;
    final pattern = RegExp(r'([a-zA-Z0-9]+)\s*\(([^)]*)\)');
    for (final match in pattern.allMatches(text)) {
      final name = (match.group(1) ?? '').toLowerCase();
      final arguments = RegExp(
        r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[a-z%]*',
      ).allMatches(match.group(2) ?? '').map((m) => m.group(0) ?? '').toList();
      double value(int index, [double fallback = 0]) {
        if (index >= arguments.length) return fallback;
        return _number(arguments[index]);
      }

      final step = switch (name) {
        'translate' => translate(value(0), value(1)),
        'translatex' => translate(value(0), 0),
        'translatey' => translate(0, value(0)),
        'scale' => scale(value(0, 1), value(1, value(0, 1))),
        'scalex' => scale(value(0, 1), 1),
        'scaley' => scale(1, value(0, 1)),
        'rotate' || 'rotatez' => _rotateAbout(value(0), value(1), value(2)),
        'skewx' => Affine(1, 0, math.tan(value(0) * math.pi / 180), 1, 0, 0),
        'skewy' => Affine(1, math.tan(value(0) * math.pi / 180), 0, 1, 0, 0),
        'matrix' => Affine(
          value(0, 1),
          value(1),
          value(2),
          value(3, 1),
          value(4),
          value(5),
        ),
        _ => identity,
      };
      result = result.multiply(step);
    }
    return result;
  }

  static Affine _rotateAbout(double degrees, double cx, double cy) {
    if (cx == 0 && cy == 0) return rotate(degrees);
    return translate(
      cx,
      cy,
    ).multiply(rotate(degrees)).multiply(translate(-cx, -cy));
  }

  static double _number(String token) {
    final match = RegExp(
      r'^([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([a-z%]*)$',
    ).firstMatch(token);
    if (match == null) return 0;
    final number = double.tryParse(match.group(1) ?? '') ?? 0;
    return switch (match.group(2)) {
      'rad' => number * 180 / math.pi,
      'turn' => number * 360,
      'grad' => number * 0.9,
      _ => number,
    };
  }
}
