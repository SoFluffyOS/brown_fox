import 'dart:math' as math;

import 'package:fluffy_render/src/layout/matrix_blend.dart';
import 'package:fluffy_render/src/layout/transform_matrix.dart';
import 'package:fluffy_render/src/svg/svg_transform.dart';

/// One function of a transform list with its arguments as numbers and
/// units, such as `translateX(40px)`.
final class TransformFunction {
  const TransformFunction(this.name, this.values, this.units);

  /// The name in lower case.
  final String name;

  /// The arguments; `perspective(none)` holds an infinite distance.
  final List<double> values;

  /// The unit of each value, empty for a plain number.
  final List<String> units;

  /// Whether a value depends on the box or the font, which a matrix needs
  /// to be worked out.
  bool get isRelative =>
      units.any((unit) => unit == '%' || unit == 'em' || unit == 'rem');

  /// The matrix of the function for a box of [width] by [height], or `null`
  /// for one that changes nothing.
  TransformMatrix? toMatrix({
    required double width,
    required double height,
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    double value(int index, double fallback) {
      if (index >= values.length) return fallback;
      return Affine.angleOrNumber(values[index], units[index]);
    }

    double length(int index, double basis) {
      if (index >= values.length) return 0;
      final number = values[index];
      return switch (units[index]) {
        '%' => number * basis / 100,
        'rem' => number * rootFontSize,
        'em' => number * fontSize,
        _ => number,
      };
    }

    return TransformMatrix.step(name, value, length, width, height);
  }

  bool sameAs(TransformFunction other) {
    if (name != other.name || values.length != other.values.length) {
      return false;
    }
    for (var index = 0; index < values.length; index++) {
      if (values[index] != other.values[index]) return false;
      if (units[index] != other.units[index]) return false;
    }
    return true;
  }
}

/// The part of a blend whose functions did not pair up: the two lists
/// blended as matrices, [t] of the way, once the box they apply to is
/// known.
final class TransformTail {
  const TransformTail(this.from, this.to, this.t);

  final TransformList from;
  final TransformList to;
  final double t;

  TransformMatrix toMatrix({
    required double width,
    required double height,
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    final start = from.toMatrix(
      width: width,
      height: height,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    final end = to.toMatrix(
      width: width,
      height: height,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    return MatrixBlend.blend(start, end, t) ??
        switch (t < 0.5) {
          true => start,
          false => end,
        };
  }
}

/// A CSS transform list read once into numbers, so an animation blends it
/// and a painter applies it on every frame without writing or reading text.
final class TransformList {
  const TransformList(this.functions, [this.tail]);

  /// `none`, the identity.
  static const none = TransformList([]);

  final List<TransformFunction> functions;

  /// What comes after [functions], blended as matrices.
  final TransformTail? tail;

  bool get isNone => functions.isEmpty && tail == null;

  static final RegExp _function = RegExp(r'([a-zA-Z0-9]+)\(([^()]*)\)');
  static final RegExp _argument = RegExp(
    r'([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([a-zA-Z%]*)|(none)',
  );

  /// Reads [text], or returns `null` for a list numbers cannot carry, such
  /// as one with `calc()`.
  static TransformList? parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'none') return none;
    if (trimmed.contains('calc') ||
        trimmed.contains('var(') ||
        trimmed.contains('min(') ||
        trimmed.contains('max(') ||
        trimmed.contains('clamp(')) {
      return null;
    }
    final functions = <TransformFunction>[];
    var covered = 0;
    for (final match in _function.allMatches(trimmed)) {
      final between = trimmed.substring(covered, match.start).trim();
      if (between.isNotEmpty) return null;
      covered = match.end;
      final values = <double>[];
      final units = <String>[];
      for (final argument in _argument.allMatches(match.group(2) ?? '')) {
        if (argument.group(3) != null) {
          values.add(double.infinity);
          units.add('');
          continue;
        }
        values.add(double.tryParse(argument.group(1) ?? '') ?? 0);
        units.add((argument.group(2) ?? '').toLowerCase());
      }
      functions.add(
        TransformFunction((match.group(1) ?? '').toLowerCase(), values, units),
      );
    }
    if (trimmed.substring(covered).trim().isNotEmpty) return null;
    return TransformList(functions);
  }

  /// The identity written as [function] is, which `none` blends as.
  static TransformFunction _identityOf(TransformFunction function) {
    final name = function.name;
    final values = switch (name) {
      'scale' || 'scalex' || 'scaley' || 'scalez' || 'scale3d' => [
        for (final _ in function.values) 1.0,
      ],
      'rotate3d' => [...function.values.take(3), 0.0],
      'perspective' => [double.infinity],
      'matrix' => [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
      'matrix3d' => [
        for (var index = 0; index < 16; index++)
          switch (index % 5 == 0) {
            true => 1.0,
            false => 0.0,
          },
      ],
      _ => [for (final _ in function.values) 0.0],
    };
    final units = switch (name) {
      'perspective' => const [''],
      'matrix' || 'matrix3d' => [for (final _ in values) ''],
      _ => function.units,
    };
    return TransformFunction(name, values, units);
  }

  /// The identity written with the functions of [other], which `none`
  /// blends as.
  static TransformList _identityLike(TransformList other) => TransformList([
    for (final function in other.functions) _identityOf(function),
  ]);

  /// The list [t] of the way from [from] to [to], as CSS Transforms 2 blends
  /// them: `none` as the identity of the other list, the leading functions
  /// that share a primitive one by one, and what follows as matrices; a
  /// shorter list that lines up all the way is padded with identities.
  static TransformList lerp(TransformList from, TransformList to, double t) {
    if (from.tail != null || to.tail != null) {
      return TransformList(const [], TransformTail(from, to, t));
    }
    final left = switch (from.isNone && !to.isNone) {
      true => _identityLike(to),
      false => from,
    };
    final right = switch (to.isNone && !from.isNone) {
      true => _identityLike(from),
      false => to,
    };
    final shorter = math.min(left.functions.length, right.functions.length);
    final blended = <TransformFunction>[];
    var index = 0;
    while (index < shorter) {
      final pair = _blendPair(left.functions[index], right.functions[index], t);
      if (pair == null) break;
      blended.add(pair);
      index++;
    }
    // A shorter list that lines up all the way is padded with the identity
    // of what the longer one goes on with.
    if (index == shorter) {
      for (; index < left.functions.length; index++) {
        final function = left.functions[index];
        blended.add(_blendPair(function, _identityOf(function), t) ?? function);
      }
      for (; index < right.functions.length; index++) {
        final function = right.functions[index];
        blended.add(_blendPair(_identityOf(function), function, t) ?? function);
      }
      return TransformList(blended);
    }
    return TransformList(
      blended,
      TransformTail(
        TransformList(left.functions.sublist(index)),
        TransformList(right.functions.sublist(index)),
        t,
      ),
    );
  }

  /// Two functions blended one to one: as written when they are the same
  /// function, as their common primitive when they share one; `null` when
  /// they do not, or their units cannot mix.
  static TransformFunction? _blendPair(
    TransformFunction a,
    TransformFunction b,
    double t,
  ) {
    final sameForm = a.name == b.name && a.values.length == b.values.length;
    if (sameForm && a.name == 'rotate3d') return _blendRotations(a, b, t);
    if (sameForm && (a.name == 'matrix' || a.name == 'matrix3d')) {
      return _blendMatrices(a, b, t);
    }
    if (sameForm) return _blendValues(a.name, a, b, t);
    final primitiveA = _primitive(a);
    final primitiveB = _primitive(b);
    if (primitiveA == null || primitiveB == null) return null;
    if (primitiveA.name != primitiveB.name) return null;
    if (primitiveA.name == 'rotate3d') {
      return _blendRotations(primitiveA, primitiveB, t);
    }
    return _blendValues(primitiveA.name, primitiveA, primitiveB, t);
  }

  /// Two `matrix()` or `matrix3d()` blended through their decompositions.
  static TransformFunction? _blendMatrices(
    TransformFunction a,
    TransformFunction b,
    double t,
  ) {
    final start = a.toMatrix(width: 0, height: 0);
    final end = b.toMatrix(width: 0, height: 0);
    if (start == null || end == null) return null;
    final blended = MatrixBlend.blend(start, end, t);
    if (blended == null) return null;
    final values = switch (blended.is2D) {
      true => [
        blended.a,
        blended.b,
        blended.c,
        blended.d,
        blended.e,
        blended.f,
      ],
      false => List.of(blended.storage),
    };
    return TransformFunction(
      switch (blended.is2D) {
        true => 'matrix',
        false => 'matrix3d',
      },
      values,
      [for (final _ in values) ''],
    );
  }

  static TransformFunction? _blendValues(
    String name,
    TransformFunction a,
    TransformFunction b,
    double t,
  ) {
    final values = <double>[];
    final units = <String>[];
    for (var at = 0; at < a.values.length; at++) {
      var unitA = a.units[at];
      var unitB = b.units[at];
      var x = a.values[at];
      var y = b.values[at];
      final angles = _isAngle(unitA) && _isAngle(unitB);
      if (angles && unitA != unitB) {
        x = Affine.angleOrNumber(x, unitA);
        y = Affine.angleOrNumber(y, unitB);
        unitA = 'deg';
        unitB = 'deg';
      }
      final differ = unitA.isNotEmpty && unitB.isNotEmpty && unitA != unitB;
      if (differ) return null;
      values.add(switch (name == 'perspective') {
        true => _blendDistance(x, y, t),
        false => x + (y - x) * t,
      });
      units.add(switch (unitA.isEmpty) {
        true => unitB,
        false => unitA,
      });
    }
    return TransformFunction(name, values, units);
  }

  /// Perspective distances blend through their inverse, so `none` (an
  /// infinite distance) comes in smoothly.
  static double _blendDistance(double a, double b, double t) {
    final inverseA = 1 / math.max(a, 1);
    final inverseB = 1 / math.max(b, 1);
    final inverse = inverseA + (inverseB - inverseA) * t;
    if (inverse <= 0) return double.infinity;
    return 1 / inverse;
  }

  static bool _isAngle(String unit) =>
      unit == 'deg' || unit == 'rad' || unit == 'turn' || unit == 'grad';

  /// Two `rotate3d()`: about one axis the angle blends, about two the
  /// rotations blend along a great arc, as a matrix.
  static TransformFunction _blendRotations(
    TransformFunction a,
    TransformFunction b,
    double t,
  ) {
    final angleA = Affine.angleOrNumber(a.values[3], a.units[3]);
    final angleB = Affine.angleOrNumber(b.values[3], b.units[3]);
    final axisA = _unit(a.values[0], a.values[1], a.values[2]);
    final axisB = _unit(b.values[0], b.values[1], b.values[2]);
    final sameAxis =
        (axisA.$1 - axisB.$1).abs() < 1e-9 &&
        (axisA.$2 - axisB.$2).abs() < 1e-9 &&
        (axisA.$3 - axisB.$3).abs() < 1e-9;
    // A turn of nothing takes the other's axis.
    final axis = switch ((sameAxis, angleA == 0, angleB == 0)) {
      (true, _, _) || (_, _, true) => axisA,
      (_, true, _) => axisB,
      _ => null,
    };
    if (axis != null) {
      final (x, y, z) = axis;
      return TransformFunction(
        'rotate3d',
        [x, y, z, angleA + (angleB - angleA) * t],
        const ['', '', '', 'deg'],
      );
    }
    final matrix = MatrixBlend.rotation(
      (axisA.$1, axisA.$2, axisA.$3, angleA),
      (axisB.$1, axisB.$2, axisB.$3, angleB),
      t,
    );
    return TransformFunction('matrix3d', List.of(matrix.storage), [
      for (var index = 0; index < 16; index++) '',
    ]);
  }

  static (double, double, double) _unit(double x, double y, double z) {
    final length = math.sqrt(x * x + y * y + z * z);
    if (length == 0) return (0, 0, 1);
    return (x / length, y / length, z / length);
  }

  /// The primitive [function] is a form of, which two different functions
  /// blend as; `null` for a matrix, which only blends as one.
  static TransformFunction? _primitive(TransformFunction function) {
    final v = function.values;
    final u = function.units;
    double at(int index, double fallback) => switch (index < v.length) {
      true => v[index],
      false => fallback,
    };
    String unitAt(int index) => switch (index < u.length) {
      true => u[index],
      false => '',
    };
    const plain = ['', '', ''];
    return switch (function.name) {
      'translate' => TransformFunction(
        'translate3d',
        [at(0, 0), at(1, 0), 0],
        [unitAt(0), unitAt(1), ''],
      ),
      'translatex' => TransformFunction(
        'translate3d',
        [at(0, 0), 0, 0],
        [unitAt(0), '', ''],
      ),
      'translatey' => TransformFunction(
        'translate3d',
        [0, at(0, 0), 0],
        ['', unitAt(0), ''],
      ),
      'translatez' => TransformFunction(
        'translate3d',
        [0, 0, at(0, 0)],
        ['', '', unitAt(0)],
      ),
      'scale' => TransformFunction('scale3d', [
        at(0, 1),
        at(1, at(0, 1)),
        1,
      ], plain),
      'scalex' => TransformFunction('scale3d', [at(0, 1), 1, 1], plain),
      'scaley' => TransformFunction('scale3d', [1, at(0, 1), 1], plain),
      'scalez' => TransformFunction('scale3d', [1, 1, at(0, 1)], plain),
      'rotate' || 'rotatez' => TransformFunction(
        'rotate3d',
        [0, 0, 1, at(0, 0)],
        ['', '', '', unitAt(0)],
      ),
      'rotatex' => TransformFunction(
        'rotate3d',
        [1, 0, 0, at(0, 0)],
        ['', '', '', unitAt(0)],
      ),
      'rotatey' => TransformFunction(
        'rotate3d',
        [0, 1, 0, at(0, 0)],
        ['', '', '', unitAt(0)],
      ),
      'skew' => TransformFunction(
        'skew',
        [at(0, 0), at(1, 0)],
        [unitAt(0), unitAt(1)],
      ),
      'skewx' => TransformFunction('skew', [at(0, 0), 0], [unitAt(0), '']),
      'skewy' => TransformFunction('skew', [0, at(0, 0)], ['', unitAt(0)]),
      'translate3d' || 'scale3d' || 'rotate3d' || 'perspective' => function,
      _ => null,
    };
  }

  /// Whether [other] draws the same: the same functions and the same tail.
  bool sameAs(TransformList? other) {
    if (identical(this, other)) return true;
    if (other == null) return false;
    if (functions.length != other.functions.length) return false;
    for (var index = 0; index < functions.length; index++) {
      if (!functions[index].sameAs(other.functions[index])) return false;
    }
    final mine = tail;
    final theirs = other.tail;
    if (mine == null || theirs == null) return mine == theirs;
    return identical(mine.from, theirs.from) &&
        identical(mine.to, theirs.to) &&
        mine.t == theirs.t;
  }

  /// The matrix of the list for a box of [width] by [height], before its
  /// origin is applied.
  TransformMatrix toMatrix({
    required double width,
    required double height,
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    var result = TransformMatrix.identity();
    for (final function in functions) {
      final step = function.toMatrix(
        width: width,
        height: height,
        fontSize: fontSize,
        rootFontSize: rootFontSize,
      );
      if (step != null) result = result.multiply(step);
    }
    if (tail case final rest?) {
      result = result.multiply(
        rest.toMatrix(
          width: width,
          height: height,
          fontSize: fontSize,
          rootFontSize: rootFontSize,
        ),
      );
    }
    return result;
  }

  /// The list written as CSS, the tail as the `matrix()` or `matrix3d()` it
  /// blends to; `null` when the tail needs the box or the font to be worked
  /// out.
  String? toCss() {
    final parts = [
      for (final function in functions)
        '${function.name}(${_arguments(function)})',
    ];
    if (tail case final rest?) {
      final relative = [
        ...rest.from.functions,
        ...rest.to.functions,
      ].any((function) => function.isRelative);
      final nested = rest.from.tail != null || rest.to.tail != null;
      if (relative || nested) return null;
      final matrix = rest.toMatrix(width: 0, height: 0);
      parts.add(switch (matrix.is2D) {
        true =>
          'matrix(${[matrix.a, matrix.b, matrix.c, matrix.d, matrix.e, matrix.f].map(_number).join(', ')})',
        false => 'matrix3d(${matrix.storage.map(_number).join(', ')})',
      });
    }
    if (parts.isEmpty) return 'none';
    return parts.join(' ');
  }

  static String _arguments(TransformFunction function) => [
    for (var at = 0; at < function.values.length; at++)
      _written(function.values[at], function.units[at]),
  ].join(', ');

  static String _written(double value, String unit) {
    if (value.isInfinite) return 'none';
    return '${value.toStringAsFixed(4)}$unit';
  }

  static final RegExp _trailingZeros = RegExp(r'\.?0+$');

  static String _number(double value) {
    final fixed = value.toStringAsFixed(6);
    final trimmed = switch (fixed.contains('.')) {
      true => fixed.replaceFirst(_trailingZeros, ''),
      false => fixed,
    };
    return switch (trimmed) {
      '-0' => '0',
      _ => trimmed,
    };
  }
}
