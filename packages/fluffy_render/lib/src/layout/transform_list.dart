import 'package:fluffy_render/src/svg/svg_transform.dart';

/// One function of a transform list with its arguments as numbers and
/// units, such as `translateX(40px)`.
final class TransformFunction {
  const TransformFunction(this.name, this.values, this.units);

  /// The name in lower case.
  final String name;
  final List<double> values;

  /// The unit of each value, empty for a plain number.
  final List<String> units;
}

/// A CSS transform list read once into numbers, so an animation blends it
/// and a painter applies it on every frame without writing or reading text.
final class TransformList {
  const TransformList(this.functions);

  /// `none`, the identity.
  static const none = TransformList([]);

  final List<TransformFunction> functions;

  bool get isNone => functions.isEmpty;

  static final RegExp _function = RegExp(r'([a-zA-Z0-9]+)\(([^()]*)\)');
  static final RegExp _argument = RegExp(
    r'([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([a-zA-Z%]*)',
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

  static double _identityOf(String name) => switch (name) {
    'scale' || 'scalex' || 'scaley' || 'scalez' || 'scale3d' => 1,
    _ => 0,
  };

  /// The identity written with the functions of [other], which `none`
  /// blends as.
  static TransformList _identityLike(TransformList other) => TransformList([
    for (final function in other.functions)
      TransformFunction(function.name, [
        for (var index = 0; index < function.values.length; index++)
          _identityOf(function.name),
      ], function.units),
  ]);

  /// The list [t] of the way from [from] to [to], function by function;
  /// `null` when the two do not line up.
  static TransformList? lerp(TransformList from, TransformList to, double t) {
    final left = switch (from.isNone && !to.isNone) {
      true => _identityLike(to),
      false => from,
    };
    final right = switch (to.isNone && !from.isNone) {
      true => _identityLike(from),
      false => to,
    };
    if (left.functions.length != right.functions.length) return null;
    final blended = <TransformFunction>[];
    for (var index = 0; index < left.functions.length; index++) {
      final a = left.functions[index];
      final b = right.functions[index];
      if (a.name != b.name || a.values.length != b.values.length) return null;
      final values = <double>[];
      final units = <String>[];
      for (var at = 0; at < a.values.length; at++) {
        final unitA = a.units[at];
        final unitB = b.units[at];
        final differ = unitA.isNotEmpty && unitB.isNotEmpty && unitA != unitB;
        if (differ) return null;
        values.add(a.values[at] + (b.values[at] - a.values[at]) * t);
        units.add(switch (unitA.isEmpty) {
          true => unitB,
          false => unitA,
        });
      }
      blended.add(TransformFunction(a.name, values, units));
    }
    return TransformList(blended);
  }

  /// The matrix of the list for a box of [width] by [height], before its
  /// origin is applied.
  Affine toAffine({
    required double width,
    required double height,
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    var result = Affine.identity;
    for (final function in functions) {
      final values = function.values;
      final units = function.units;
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

      result = result.multiply(
        Affine.step(function.name, value, length, width, height),
      );
    }
    return result;
  }
}
