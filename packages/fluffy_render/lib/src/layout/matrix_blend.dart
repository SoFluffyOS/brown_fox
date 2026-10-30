import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_render/src/layout/transform_matrix.dart';

/// Blends two transform matrices as CSS Transforms 2 says: each is broken
/// into translation, rotation, scale, skew and perspective, the parts are
/// blended, and the result is put back together. Two 2D matrices blend
/// through the 2D decomposition, with one angle; any 3D one through the 3D
/// decomposition, with a quaternion.
abstract final class MatrixBlend {
  /// The matrix [t] of the way from [from] to [to], or `null` when one of
  /// them cannot be decomposed (it flattens something to nothing), and the
  /// blend switches from one to the other halfway instead.
  static TransformMatrix? blend(
    TransformMatrix from,
    TransformMatrix to,
    double t,
  ) {
    if (from.is2D && to.is2D) {
      final start = _Decomposed2D.of(from);
      final end = _Decomposed2D.of(to);
      if (start == null || end == null) return null;
      return start.blend(end, t).compose();
    }
    final start = _Decomposed3D.of(from);
    final end = _Decomposed3D.of(to);
    if (start == null || end == null) return null;
    return start.blend(end, t).compose();
  }

  /// The rotation of [t] of the way between two rotations about the axes
  /// ([ax], [ay], [az]) by [aDegrees] and ([bx], [by], [bz]) by [bDegrees],
  /// along the shorter great arc of their quaternions as CSS slerps them.
  static TransformMatrix rotation(
    (double, double, double, double) from,
    (double, double, double, double) to,
    double t,
  ) {
    final start = _quaternion(from);
    final end = _quaternion(to);
    return _rotationMatrix(_slerp(start, end, t));
  }

  static List<double> _quaternion((double, double, double, double) rotation) {
    final (x, y, z, degrees) = rotation;
    final length = math.sqrt(x * x + y * y + z * z);
    if (length == 0) return [0, 0, 0, 1];
    final half = degrees * math.pi / 360;
    final sine = math.sin(half) / length;
    return [x * sine, y * sine, z * sine, math.cos(half)];
  }

  static List<double> _slerp(List<double> a, List<double> b, double t) {
    var product = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];
    product = product.clamp(-1.0, 1.0);
    if ((product - 1).abs() < 1e-9 || (product + 1).abs() < 1e-9) {
      return List.of(a);
    }
    final theta = math.acos(product);
    final w = math.sin(t * theta) / math.sqrt(1 - product * product);
    final first = math.cos(t * theta) - product * w;
    return [for (var i = 0; i < 4; i++) a[i] * first + b[i] * w];
  }

  /// The rotation matrix of the unit quaternion [q], turning as
  /// [TransformMatrix.rotation] does about the same axis.
  static TransformMatrix _rotationMatrix(List<double> q) {
    final [x, y, z, w] = q;
    return TransformMatrix(
      Float64List.fromList([
        1 - 2 * (y * y + z * z),
        2 * (x * y + z * w),
        2 * (x * z - y * w),
        0,
        2 * (x * y - z * w),
        1 - 2 * (x * x + z * z),
        2 * (y * z + x * w),
        0,
        2 * (x * z + y * w),
        2 * (y * z - x * w),
        1 - 2 * (x * x + y * y),
        0,
        0,
        0,
        0,
        1,
      ]),
    );
  }
}

/// A 2D matrix as CSS Transforms 1 decomposes it: a translation, a
/// rotation, a scale, and what remains of the 2x2 part.
final class _Decomposed2D {
  _Decomposed2D(
    this.translateX,
    this.translateY,
    this.scaleX,
    this.scaleY,
    this.angle,
    this.m11,
    this.m12,
    this.m21,
    this.m22,
  );

  final double translateX;
  final double translateY;
  final double scaleX;
  final double scaleY;

  /// In degrees.
  final double angle;
  final double m11;
  final double m12;
  final double m21;
  final double m22;

  static _Decomposed2D? of(TransformMatrix matrix) {
    var row0x = matrix.a;
    var row0y = matrix.b;
    var row1x = matrix.c;
    var row1y = matrix.d;
    var scaleX = math.sqrt(row0x * row0x + row0y * row0y);
    var scaleY = math.sqrt(row1x * row1x + row1y * row1y);
    final determinant = row0x * row1y - row0y * row1x;
    if (determinant == 0) return null;
    // A flip shows as a negative scale on one axis.
    if (determinant < 0) {
      if (row0x < row1y) {
        scaleX = -scaleX;
      } else {
        scaleY = -scaleY;
      }
    }
    if (scaleX != 0) {
      row0x /= scaleX;
      row0y /= scaleX;
    }
    if (scaleY != 0) {
      row1x /= scaleY;
      row1y /= scaleY;
    }
    final radians = math.atan2(row0y, row0x);
    if (radians != 0) {
      // The rotation is taken out of what remains of the 2x2 part.
      final sine = -row0y;
      final cosine = row0x;
      final (a, b, c, d) = (row0x, row0y, row1x, row1y);
      row0x = cosine * a + sine * c;
      row0y = cosine * b + sine * d;
      row1x = -sine * a + cosine * c;
      row1y = -sine * b + cosine * d;
    }
    return _Decomposed2D(
      matrix.e,
      matrix.f,
      scaleX,
      scaleY,
      radians * 180 / math.pi,
      row0x,
      row0y,
      row1x,
      row1y,
    );
  }

  _Decomposed2D blend(_Decomposed2D to, double t) {
    var fromScaleX = scaleX;
    var fromScaleY = scaleY;
    var fromAngle = angle;
    var toAngle = to.angle;
    // A flip on one axis against one on the other is a half turn instead.
    final crossed =
        (scaleX < 0 && to.scaleY < 0) || (scaleY < 0 && to.scaleX < 0);
    if (crossed) {
      fromScaleX = -fromScaleX;
      fromScaleY = -fromScaleY;
      fromAngle += switch (fromAngle < 0) {
        true => 180,
        false => -180,
      };
    }
    // Turn the short way round.
    if (fromAngle == 0) fromAngle = 360;
    if (toAngle == 0) toAngle = 360;
    if ((fromAngle - toAngle).abs() > 180) {
      if (fromAngle > toAngle) {
        fromAngle -= 360;
      } else {
        toAngle -= 360;
      }
    }
    double mix(double a, double b) => a + (b - a) * t;
    return _Decomposed2D(
      mix(translateX, to.translateX),
      mix(translateY, to.translateY),
      mix(fromScaleX, to.scaleX),
      mix(fromScaleY, to.scaleY),
      mix(fromAngle, toAngle),
      mix(m11, to.m11),
      mix(m12, to.m12),
      mix(m21, to.m21),
      mix(m22, to.m22),
    );
  }

  TransformMatrix compose() =>
      TransformMatrix.affine(
            m11,
            m12,
            m21,
            m22,
            translateX,
            translateY,
          )
          .multiply(TransformMatrix.rotation(0, 0, 1, angle))
          .multiply(TransformMatrix.scaling(scaleX, scaleY));
}

/// A 3D matrix as CSS Transforms 2 decomposes it: perspective, translation,
/// a rotation as a quaternion, skew and scale.
final class _Decomposed3D {
  _Decomposed3D(
    this.perspective,
    this.translate,
    this.quaternion,
    this.skew,
    this.scale,
  );

  final List<double> perspective;
  final List<double> translate;
  final List<double> quaternion;

  /// The xy, xz and yz skews.
  final List<double> skew;
  final List<double> scale;

  static _Decomposed3D? of(TransformMatrix matrix) {
    final m = Float64List.fromList(matrix.storage);
    if (m[15] == 0) return null;
    for (var index = 0; index < 16; index++) {
      m[index] /= m[15];
    }
    // The matrix without its perspective row.
    final flat = Float64List.fromList(m)
      ..[3] = 0
      ..[7] = 0
      ..[11] = 0
      ..[15] = 1;
    final withoutPerspective = TransformMatrix(flat);
    if (withoutPerspective.determinant.abs() < 1e-12) return null;
    var perspective = <double>[0, 0, 0, 1];
    final hasPerspective = m[3] != 0 || m[7] != 0 || m[11] != 0;
    if (hasPerspective) {
      final inverse = withoutPerspective.inverse();
      if (inverse == null) return null;
      final row = [m[3], m[7], m[11], m[15]];
      final n = inverse.storage;
      perspective = [
        for (var column = 0; column < 4; column++)
          row[0] * n[column * 4] +
              row[1] * n[column * 4 + 1] +
              row[2] * n[column * 4 + 2] +
              row[3] * n[column * 4 + 3],
      ];
    }
    final translate = [m[12], m[13], m[14]];
    final rows = [
      [m[0], m[1], m[2]],
      [m[4], m[5], m[6]],
      [m[8], m[9], m[10]],
    ];
    final scale = [0.0, 0.0, 0.0];
    final skew = [0.0, 0.0, 0.0];
    scale[0] = _length(rows[0]);
    rows[0] = _normalized(rows[0]);
    skew[0] = _dot(rows[0], rows[1]);
    rows[1] = _combine(rows[1], rows[0], 1, -skew[0]);
    scale[1] = _length(rows[1]);
    rows[1] = _normalized(rows[1]);
    if (scale[1] != 0) skew[0] /= scale[1];
    skew[1] = _dot(rows[0], rows[2]);
    rows[2] = _combine(rows[2], rows[0], 1, -skew[1]);
    skew[2] = _dot(rows[1], rows[2]);
    rows[2] = _combine(rows[2], rows[1], 1, -skew[2]);
    scale[2] = _length(rows[2]);
    rows[2] = _normalized(rows[2]);
    if (scale[2] != 0) {
      skew[1] /= scale[2];
      skew[2] /= scale[2];
    }
    // A mirrored frame has its scale and axes turned round.
    final cross = _cross(rows[1], rows[2]);
    if (_dot(rows[0], cross) < 0) {
      for (var i = 0; i < 3; i++) {
        scale[i] = -scale[i];
        rows[i] = [for (final value in rows[i]) -value];
      }
    }
    final quaternion = [
      0.5 * math.sqrt(math.max(1 + rows[0][0] - rows[1][1] - rows[2][2], 0)),
      0.5 * math.sqrt(math.max(1 - rows[0][0] + rows[1][1] - rows[2][2], 0)),
      0.5 * math.sqrt(math.max(1 - rows[0][0] - rows[1][1] + rows[2][2], 0)),
      0.5 * math.sqrt(math.max(1 + rows[0][0] + rows[1][1] + rows[2][2], 0)),
    ];
    if (rows[2][1] > rows[1][2]) quaternion[0] = -quaternion[0];
    if (rows[0][2] > rows[2][0]) quaternion[1] = -quaternion[1];
    if (rows[1][0] > rows[0][1]) quaternion[2] = -quaternion[2];
    return _Decomposed3D(perspective, translate, quaternion, skew, scale);
  }

  _Decomposed3D blend(_Decomposed3D to, double t) {
    List<double> mix(List<double> a, List<double> b) => [
      for (var i = 0; i < a.length; i++) a[i] + (b[i] - a[i]) * t,
    ];
    return _Decomposed3D(
      mix(perspective, to.perspective),
      mix(translate, to.translate),
      MatrixBlend._slerp(quaternion, to.quaternion, t),
      mix(skew, to.skew),
      mix(scale, to.scale),
    );
  }

  TransformMatrix compose() {
    final perspectiveMatrix = TransformMatrix(
      Float64List.fromList([
        1,
        0,
        0,
        perspective[0],
        0,
        1,
        0,
        perspective[1],
        0,
        0,
        1,
        perspective[2],
        0,
        0,
        0,
        perspective[3],
      ]),
    );
    final skewMatrix = TransformMatrix.identity();
    skewMatrix.storage
      ..[4] = skew[0]
      ..[8] = skew[1]
      ..[9] = skew[2];
    return perspectiveMatrix
        .multiply(
          TransformMatrix.translation(translate[0], translate[1], translate[2]),
        )
        .multiply(MatrixBlend._rotationMatrix(quaternion))
        .multiply(skewMatrix)
        .multiply(TransformMatrix.scaling(scale[0], scale[1], scale[2]));
  }

  static double _length(List<double> v) =>
      math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);

  static List<double> _normalized(List<double> v) {
    final length = _length(v);
    if (length == 0) return v;
    return [for (final value in v) value / length];
  }

  static double _dot(List<double> a, List<double> b) =>
      a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

  static List<double> _combine(
    List<double> a,
    List<double> b,
    double scaleA,
    double scaleB,
  ) => [for (var i = 0; i < 3; i++) a[i] * scaleA + b[i] * scaleB];

  static List<double> _cross(List<double> a, List<double> b) => [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0],
  ];
}
