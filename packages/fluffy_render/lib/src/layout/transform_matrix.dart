import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_render/src/svg/svg_transform.dart';

/// A CSS transform as a 4x4 matrix, kept column-major as `Canvas.transform`
/// takes it: [storage] at `column * 4 + row`. A point is a column vector,
/// so `a.multiply(b)` applies `b` first.
final class TransformMatrix {
  const TransformMatrix(this.storage);

  /// The matrix of the 2D affine transform `[a c e; b d f; 0 0 1]`.
  factory TransformMatrix.affine(
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
  ) => TransformMatrix(
    Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, e, f, 0, 1]),
  );

  factory TransformMatrix.fromAffine(Affine affine) => TransformMatrix.affine(
    affine.a,
    affine.b,
    affine.c,
    affine.d,
    affine.e,
    affine.f,
  );

  /// The matrix of 16 [values] in the order `matrix3d()` writes them.
  factory TransformMatrix.fromList(List<double> values) =>
      TransformMatrix(Float64List.fromList(values));

  factory TransformMatrix.identity() => TransformMatrix(_identity());

  factory TransformMatrix.translation(double x, double y, [double z = 0]) =>
      TransformMatrix(
        _identity()
          ..[12] = x
          ..[13] = y
          ..[14] = z,
      );

  factory TransformMatrix.scaling(double x, double y, [double z = 1]) =>
      TransformMatrix(
        _identity()
          ..[0] = x
          ..[5] = y
          ..[10] = z,
      );

  /// A turn of [degrees] about the axis ([x], [y], [z]), clockwise as one
  /// looks along the axis towards the origin, as `rotate3d()` makes it.
  factory TransformMatrix.rotation(
    double x,
    double y,
    double z,
    double degrees,
  ) {
    final length = math.sqrt(x * x + y * y + z * z);
    if (length == 0) return TransformMatrix.identity();
    final radians = degrees * math.pi / 180;
    final aboutZ = x == 0 && y == 0;
    if (aboutZ) {
      // Exact sines and cosines, as Chrome reads a plain `rotate()`.
      final sine = math.sin(radians) * z.sign;
      final cosine = math.cos(radians);
      return TransformMatrix.affine(cosine, sine, -sine, cosine, 0, 0);
    }
    final ux = x / length;
    final uy = y / length;
    final uz = z / length;
    final half = radians / 2;
    final sc = math.sin(half) * math.cos(half);
    final sq = math.sin(half) * math.sin(half);
    return TransformMatrix(
      Float64List.fromList([
        1 - 2 * (uy * uy + uz * uz) * sq,
        2 * (ux * uy * sq + uz * sc),
        2 * (ux * uz * sq - uy * sc),
        0,
        2 * (ux * uy * sq - uz * sc),
        1 - 2 * (ux * ux + uz * uz) * sq,
        2 * (uy * uz * sq + ux * sc),
        0,
        2 * (ux * uz * sq + uy * sc),
        2 * (uy * uz * sq - ux * sc),
        1 - 2 * (ux * ux + uy * uy) * sq,
        0,
        0,
        0,
        0,
        1,
      ]),
    );
  }

  /// `skew()` by angles in degrees.
  factory TransformMatrix.skew(double xDegrees, double yDegrees) =>
      TransformMatrix.affine(
        1,
        math.tan(yDegrees * math.pi / 180),
        math.tan(xDegrees * math.pi / 180),
        1,
        0,
        0,
      );

  /// `perspective()` at [distance]; under one pixel counts as one, as CSS
  /// renders it, and `null` (`none`) is the identity.
  factory TransformMatrix.perspective(double? distance) {
    if (distance == null || distance.isInfinite) {
      return TransformMatrix.identity();
    }
    return TransformMatrix(_identity()..[11] = -1 / math.max(distance, 1));
  }

  /// The matrix of the CSS transform list [text] for a box of [width] by
  /// [height], before its origin is applied.
  factory TransformMatrix.parse(
    String text, {
    double width = 0,
    double height = 0,
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    var result = TransformMatrix.identity();
    Affine.visitFunctions(
      text,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      (name, value, length) {
        final next = step(name, value, length, width, height);
        if (next case final matrix?) result = result.multiply(matrix);
      },
    );
    return result;
  }

  /// One transform function [name] (lower case), reading its arguments
  /// through [value], with a fallback for one left out, angles in degrees,
  /// and its lengths through [length], against the box [width] or
  /// [height]; `null` for the identity.
  static TransformMatrix? step(
    String name,
    double Function(int index, double fallback) value,
    double Function(int index, double basis) length,
    double width,
    double height,
  ) => switch (name) {
    'translate' => TransformMatrix.translation(
      length(0, width),
      length(1, height),
    ),
    'translatex' => TransformMatrix.translation(length(0, width), 0),
    'translatey' => TransformMatrix.translation(0, length(0, height)),
    'translatez' => TransformMatrix.translation(0, 0, length(0, 0)),
    'translate3d' => TransformMatrix.translation(
      length(0, width),
      length(1, height),
      length(2, 0),
    ),
    'scale' => TransformMatrix.scaling(value(0, 1), value(1, value(0, 1))),
    'scalex' => TransformMatrix.scaling(value(0, 1), 1),
    'scaley' => TransformMatrix.scaling(1, value(0, 1)),
    'scalez' => TransformMatrix.scaling(1, 1, value(0, 1)),
    'scale3d' => TransformMatrix.scaling(
      value(0, 1),
      value(1, 1),
      value(2, 1),
    ),
    'rotate' || 'rotatez' => TransformMatrix.rotation(0, 0, 1, value(0, 0)),
    'rotatex' => TransformMatrix.rotation(1, 0, 0, value(0, 0)),
    'rotatey' => TransformMatrix.rotation(0, 1, 0, value(0, 0)),
    'rotate3d' => TransformMatrix.rotation(
      value(0, 0),
      value(1, 0),
      value(2, 0),
      value(3, 0),
    ),
    'skew' => TransformMatrix.skew(value(0, 0), value(1, 0)),
    'skewx' => TransformMatrix.skew(value(0, 0), 0),
    'skewy' => TransformMatrix.skew(0, value(0, 0)),
    'matrix' => TransformMatrix.affine(
      value(0, 1),
      value(1, 0),
      value(2, 0),
      value(3, 1),
      value(4, 0),
      value(5, 0),
    ),
    'matrix3d' => TransformMatrix.fromList([
      for (var index = 0; index < 16; index++)
        value(index, switch (index % 5 == 0) {
          true => 1.0,
          false => 0.0,
        }),
    ]),
    'perspective' => TransformMatrix.perspective(length(0, 0)),
    _ => null,
  };

  final Float64List storage;

  static Float64List _identity() => Float64List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1;

  double get a => storage[0];
  double get b => storage[1];
  double get c => storage[4];
  double get d => storage[5];
  double get e => storage[12];
  double get f => storage[13];

  /// Whether it is a 2D affine transform: nothing reads or writes depth,
  /// and there is no perspective.
  bool get is2D {
    final m = storage;
    return m[2] == 0 &&
        m[3] == 0 &&
        m[6] == 0 &&
        m[7] == 0 &&
        m[8] == 0 &&
        m[9] == 0 &&
        m[10] == 1 &&
        m[11] == 0 &&
        m[14] == 0 &&
        m[15] == 1;
  }

  bool get isIdentity {
    final m = storage;
    for (var index = 0; index < 16; index++) {
      final expected = switch (index % 5 == 0) {
        true => 1.0,
        false => 0.0,
      };
      if (m[index] != expected) return false;
    }
    return true;
  }

  /// The 2D part, for a matrix that [is2D].
  Affine toAffine() => Affine(a, b, c, d, e, f);

  /// This transform applied after [other]: `this * other`.
  TransformMatrix multiply(TransformMatrix other) {
    final x = storage;
    final y = other.storage;
    final out = Float64List(16);
    for (var column = 0; column < 4; column++) {
      final y0 = y[column * 4];
      final y1 = y[column * 4 + 1];
      final y2 = y[column * 4 + 2];
      final y3 = y[column * 4 + 3];
      for (var row = 0; row < 4; row++) {
        out[column * 4 + row] =
            x[row] * y0 + x[4 + row] * y1 + x[8 + row] * y2 + x[12 + row] * y3;
      }
    }
    return TransformMatrix(out);
  }

  /// The matrix with depth dropped from what it makes, as a box that does
  /// not keep 3D draws a child into its own plane.
  TransformMatrix flattened() {
    final m = Float64List.fromList(storage);
    m[2] = 0;
    m[6] = 0;
    m[8] = 0;
    m[9] = 0;
    m[10] = 1;
    m[11] = 0;
    m[14] = 0;
    return TransformMatrix(m);
  }

  double get determinant {
    final m = storage;
    final b00 = m[0] * m[5] - m[1] * m[4];
    final b01 = m[0] * m[6] - m[2] * m[4];
    final b02 = m[0] * m[7] - m[3] * m[4];
    final b03 = m[1] * m[6] - m[2] * m[5];
    final b04 = m[1] * m[7] - m[3] * m[5];
    final b05 = m[2] * m[7] - m[3] * m[6];
    final b06 = m[8] * m[13] - m[9] * m[12];
    final b07 = m[8] * m[14] - m[10] * m[12];
    final b08 = m[8] * m[15] - m[11] * m[12];
    final b09 = m[9] * m[14] - m[10] * m[13];
    final b10 = m[9] * m[15] - m[11] * m[13];
    final b11 = m[10] * m[15] - m[11] * m[14];
    return b00 * b11 -
        b01 * b10 +
        b02 * b09 +
        b03 * b08 -
        b04 * b07 +
        b05 * b06;
  }

  /// The transform that undoes this one, or `null` when it is singular.
  TransformMatrix? inverse() {
    final m = storage;
    final b00 = m[0] * m[5] - m[1] * m[4];
    final b01 = m[0] * m[6] - m[2] * m[4];
    final b02 = m[0] * m[7] - m[3] * m[4];
    final b03 = m[1] * m[6] - m[2] * m[5];
    final b04 = m[1] * m[7] - m[3] * m[5];
    final b05 = m[2] * m[7] - m[3] * m[6];
    final b06 = m[8] * m[13] - m[9] * m[12];
    final b07 = m[8] * m[14] - m[10] * m[12];
    final b08 = m[8] * m[15] - m[11] * m[12];
    final b09 = m[9] * m[14] - m[10] * m[13];
    final b10 = m[9] * m[15] - m[11] * m[13];
    final b11 = m[10] * m[15] - m[11] * m[14];
    final det =
        b00 * b11 - b01 * b10 + b02 * b09 + b03 * b08 - b04 * b07 + b05 * b06;
    if (det.abs() < 1e-12) return null;
    final s = 1 / det;
    return TransformMatrix(
      Float64List.fromList([
        (m[5] * b11 - m[6] * b10 + m[7] * b09) * s,
        (m[2] * b10 - m[1] * b11 - m[3] * b09) * s,
        (m[13] * b05 - m[14] * b04 + m[15] * b03) * s,
        (m[10] * b04 - m[9] * b05 - m[11] * b03) * s,
        (m[6] * b08 - m[4] * b11 - m[7] * b07) * s,
        (m[0] * b11 - m[2] * b08 + m[3] * b07) * s,
        (m[14] * b02 - m[12] * b05 - m[15] * b01) * s,
        (m[8] * b05 - m[10] * b02 + m[11] * b01) * s,
        (m[4] * b10 - m[5] * b08 + m[7] * b06) * s,
        (m[1] * b08 - m[0] * b10 - m[3] * b06) * s,
        (m[12] * b04 - m[13] * b02 + m[15] * b00) * s,
        (m[9] * b02 - m[8] * b04 - m[11] * b00) * s,
        (m[5] * b07 - m[4] * b09 - m[6] * b06) * s,
        (m[0] * b09 - m[1] * b07 + m[2] * b06) * s,
        (m[13] * b01 - m[12] * b03 - m[14] * b00) * s,
        (m[8] * b03 - m[9] * b01 + m[10] * b00) * s,
      ]),
    );
  }

  /// Where the point ([x], [y]) of the plane lands, seen flat: divided by
  /// its depth weight when the matrix has perspective.
  (double, double) apply(double x, double y) {
    final m = storage;
    final outX = m[0] * x + m[4] * y + m[12];
    final outY = m[1] * x + m[5] * y + m[13];
    final w = m[3] * x + m[7] * y + m[15];
    if (w == 1) return (outX, outY);
    final weight = _visibleWeight(w);
    return (outX / weight, outY / weight);
  }

  /// The homogeneous point ([x], [y], [z], [w]) after this transform.
  (double, double, double, double) map(double x, double y, double z, double w) {
    final m = storage;
    return (
      m[0] * x + m[4] * y + m[8] * z + m[12] * w,
      m[1] * x + m[5] * y + m[9] * z + m[13] * w,
      m[2] * x + m[6] * y + m[10] * z + m[14] * w,
      m[3] * x + m[7] * y + m[11] * z + m[15] * w,
    );
  }

  /// The point of the plane this matrix maps that lands under ([x], [y]),
  /// for a matrix that is the inverse of one: the line through ([x], [y])
  /// along depth, met where it crosses the plane. `null` when the line runs
  /// along the plane, as for a box turned edge on.
  (double, double)? projectPoint(double x, double y) {
    final m = storage;
    if (m[10].abs() < 1e-12) return null;
    final z = -(m[2] * x + m[6] * y + m[14]) / m[10];
    final outX = m[0] * x + m[4] * y + m[8] * z + m[12];
    final outY = m[1] * x + m[5] * y + m[9] * z + m[13];
    final w = m[3] * x + m[7] * y + m[11] * z + m[15];
    if (w.abs() < 1e-12) return null;
    return (outX / w, outY / w);
  }

  /// Whether a plane drawn through this matrix shows its back, as
  /// `backface-visibility` reads it.
  bool get showsBack {
    final inverted = inverse();
    if (inverted == null) return false;
    return inverted.storage[10] < 0;
  }

  /// A depth weight behind the eye counts as just in front of it, so a
  /// point there lands far out instead of mirrored.
  static double _visibleWeight(double w) => switch (w > 1e-6) {
    true => w,
    false => 1e-6,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! TransformMatrix) return false;
    for (var index = 0; index < 16; index++) {
      if (storage[index] != other.storage[index]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(storage);

  @override
  String toString() => 'TransformMatrix(${storage.join(', ')})';
}
