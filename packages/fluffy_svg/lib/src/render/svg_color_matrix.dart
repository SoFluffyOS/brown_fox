import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_svg/src/geometry/geometry.dart';

/// The 5 by 4 color matrices of SVG `feColorMatrix` and of the CSS filter
/// functions, in the form `ColorFilter.matrix` takes: rows for red, green,
/// blue and alpha, offsets in 0 to 255.
abstract final class SvgColorMatrix {
  /// The matrix that changes no color.
  static const List<double> identity = <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ];

  /// The matrix of an `feColorMatrix` of [type] with [values].
  static List<double> forPrimitive(String type, String? values) {
    final numbers = [
      for (final part in (values ?? '').trim().split(svgSeparators))
        ?double.tryParse(part),
    ];
    switch (type) {
      case 'saturate':
        return saturate(switch (numbers.isEmpty) {
          true => 1,
          false => numbers.first,
        });
      case 'hueRotate':
        return hueRotate(switch (numbers.isEmpty) {
          true => 0,
          false => numbers.first,
        });
      case 'luminanceToAlpha':
        return const <double>[
          0, 0, 0, 0, 0, //
          0, 0, 0, 0, 0,
          0, 0, 0, 0, 0,
          0.2125, 0.7154, 0.0721, 0, 0,
        ];
      default:
        if (numbers.length != 20) return identity;
        return [
          for (var index = 0; index < 20; index++)
            switch (index % 5 == 4) {
              true => numbers[index] * 255,
              false => numbers[index],
            },
        ];
    }
  }

  /// The matrix of `saturate([amount])`.
  static List<double> saturate(double amount) =>
      _along(_luminance, _saturateScale, amount);

  /// The matrix of `hue-rotate([degrees])`.
  static List<double> hueRotate(double degrees) {
    final angle = degrees * math.pi / 180;
    return _along(
      _luminance,
      _hueCosine,
      math.cos(angle),
      _hueSine,
      math.sin(angle),
    );
  }

  /// The matrix of `grayscale([amount])`.
  static List<double> grayscale(double amount) =>
      _along(_grayscaleBase, _grayscaleScale, 1 - amount.clamp(0.0, 1.0));

  /// The matrix of `sepia([amount])`.
  static List<double> sepia(double amount) =>
      _along(_sepiaBase, _sepiaScale, 1 - amount.clamp(0.0, 1.0));

  /// The matrix of `invert([amount])`.
  static List<double> invert(double amount) {
    final a = amount.clamp(0.0, 1.0);
    return _diagonal(1 - 2 * a, a * 255);
  }

  /// The matrix of `brightness([amount])`.
  static List<double> brightness(double amount) => _diagonal(amount, 0);

  /// The matrix of `contrast([amount])`.
  static List<double> contrast(double amount) =>
      _diagonal(amount, (0.5 - 0.5 * amount) * 255);

  /// The matrix of `opacity([amount])`.
  static List<double> opacity(double amount) =>
      Float64List.fromList(identity)..[18] = amount.clamp(0.0, 1.0);

  /// [scale] on the colour diagonal, [offset] added to each colour, alpha
  /// kept.
  static List<double> _diagonal(double scale, double offset) => Float64List(20)
    ..[0] = scale
    ..[4] = offset
    ..[6] = scale
    ..[9] = offset
    ..[12] = scale
    ..[14] = offset
    ..[18] = 1;

  /// [base] plus [amount] times [scale] plus [other] times [second], element
  /// by element; an element a scale leaves at zero is not touched by it.
  static List<double> _along(
    List<double> base,
    List<double> scale,
    double amount, [
    List<double> second = identity,
    double other = 0,
  ]) {
    final matrix = Float64List(20);
    for (var index = 0; index < 20; index++) {
      var value = base[index];
      if (scale[index] != 0) value += amount * scale[index];
      if (!identical(second, identity) && second[index] != 0) {
        value += other * second[index];
      }
      matrix[index] = value;
    }
    return matrix;
  }

  /// Each colour channel taken as the luminance, which saturation and hue
  /// rotation move away from.
  static const List<double> _luminance = [
    0.213, 0.715, 0.072, 0, 0, //
    0.213, 0.715, 0.072, 0, 0,
    0.213, 0.715, 0.072, 0, 0,
    0, 0, 0, 1, 0,
  ];
  static const List<double> _saturateScale = [
    0.787, -0.715, -0.072, 0, 0, //
    -0.213, 0.285, -0.072, 0, 0,
    -0.213, -0.715, 0.928, 0, 0,
    0, 0, 0, 0, 0,
  ];
  static const List<double> _hueCosine = _saturateScale;
  static const List<double> _hueSine = [
    -0.213, -0.715, 0.928, 0, 0, //
    0.143, 0.140, -0.283, 0, 0,
    -0.787, 0.715, 0.072, 0, 0,
    0, 0, 0, 0, 0,
  ];
  static const List<double> _grayscaleBase = [
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ];
  static const List<double> _grayscaleScale = [
    0.7874, -0.7152, -0.0722, 0, 0, //
    -0.2126, 0.2848, -0.0722, 0, 0,
    -0.2126, -0.7152, 0.9278, 0, 0,
    0, 0, 0, 0, 0,
  ];
  static const List<double> _sepiaBase = [
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0,
    0.272, 0.534, 0.131, 0, 0,
    0, 0, 0, 1, 0,
  ];
  static const List<double> _sepiaScale = [
    0.607, -0.769, -0.189, 0, 0, //
    -0.349, 0.314, -0.168, 0, 0,
    -0.272, -0.534, 0.869, 0, 0,
    0, 0, 0, 0, 0,
  ];
}
