import 'dart:math' as math;
import 'dart:ui' as ui;

/// A parsed `filter` value: a blur, and one colour matrix that folds every
/// other function together.
final class FilterEffect {
  const FilterEffect({this.blur = 0, this.matrix});

  /// Standard deviation of the Gaussian blur, in pixels.
  final double blur;

  /// A 4x5 colour matrix in `ColorFilter.matrix` layout, or `null`.
  final List<double>? matrix;

  /// How far the effect reaches past the box it applies to.
  double get reach => blur * 3;

  ui.Paint paint() {
    final paint = ui.Paint();
    final colors = matrix;
    if (colors != null) paint.colorFilter = ui.ColorFilter.matrix(colors);
    if (blur > 0) {
      paint.imageFilter = ui.ImageFilter.blur(
        sigmaX: blur,
        sigmaY: blur,
        tileMode: ui.TileMode.decal,
      );
    }
    return paint;
  }

  /// Reads a `filter` value, or `null` for `none` and anything unusable.
  /// Functions this engine cannot draw, such as `url()` and `drop-shadow()`,
  /// are skipped.
  static FilterEffect? parse(String text, double fontSize) {
    final value = text.trim().toLowerCase();
    if (value.isEmpty || value == 'none') return null;
    var blur = 0.0;
    List<double>? matrix;
    final pattern = RegExp(r'([a-z-]+)\(([^()]*(?:\([^()]*\)[^()]*)*)\)');
    for (final match in pattern.allMatches(value)) {
      final name = match.group(1) ?? '';
      final argument = (match.group(2) ?? '').trim();
      if (name == 'blur') {
        blur += _length(argument, fontSize) ?? 0;
        continue;
      }
      final next = _functionMatrix(name, argument);
      if (next == null) continue;
      matrix = switch (matrix) {
        final current? => _multiply(next, current),
        null => next,
      };
    }
    if (blur <= 0 && matrix == null) return null;
    return FilterEffect(blur: blur, matrix: matrix);
  }

  static double? _length(String text, double fontSize) {
    final match = RegExp(r'^(-?[\d.]+)(px|em|rem)?$').firstMatch(text);
    if (match == null) return null;
    final number = double.tryParse(match.group(1) ?? '');
    if (number == null) return null;
    return switch (match.group(2)) {
      'em' || 'rem' => number * fontSize,
      _ => number,
    };
  }

  /// A number, where a percentage means that fraction; an empty argument is
  /// [fallback].
  static double? _amount(String text, double fallback) {
    if (text.isEmpty) return fallback;
    if (text.endsWith('%')) {
      final number = double.tryParse(text.substring(0, text.length - 1));
      return switch (number) {
        final value? => value / 100,
        null => null,
      };
    }
    return double.tryParse(text);
  }

  static List<double>? _functionMatrix(String name, String argument) {
    switch (name) {
      case 'brightness':
        final a = _amount(argument, 1);
        if (a == null) return null;
        return [a, 0, 0, 0, 0, 0, a, 0, 0, 0, 0, 0, a, 0, 0, 0, 0, 0, 1, 0];
      case 'contrast':
        final a = _amount(argument, 1);
        if (a == null) return null;
        final shift = (0.5 - 0.5 * a) * 255;
        return [
          a, 0, 0, 0, shift, //
          0, a, 0, 0, shift,
          0, 0, a, 0, shift,
          0, 0, 0, 1, 0,
        ];
      case 'grayscale':
        final a = _amount(argument, 1)?.clamp(0.0, 1.0);
        if (a == null) return null;
        final i = 1 - a;
        return [
          0.2126 + 0.7874 * i,
          0.7152 - 0.7152 * i,
          0.0722 - 0.0722 * i,
          0,
          0,
          0.2126 - 0.2126 * i,
          0.7152 + 0.2848 * i,
          0.0722 - 0.0722 * i,
          0,
          0,
          0.2126 - 0.2126 * i,
          0.7152 - 0.7152 * i,
          0.0722 + 0.9278 * i,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'saturate':
        final s = _amount(argument, 1);
        if (s == null) return null;
        return [
          0.213 + 0.787 * s,
          0.715 - 0.715 * s,
          0.072 - 0.072 * s,
          0,
          0,
          0.213 - 0.213 * s,
          0.715 + 0.285 * s,
          0.072 - 0.072 * s,
          0,
          0,
          0.213 - 0.213 * s,
          0.715 - 0.715 * s,
          0.072 + 0.928 * s,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'sepia':
        final a = _amount(argument, 1)?.clamp(0.0, 1.0);
        if (a == null) return null;
        final i = 1 - a;
        return [
          0.393 + 0.607 * i,
          0.769 - 0.769 * i,
          0.189 - 0.189 * i,
          0,
          0,
          0.349 - 0.349 * i,
          0.686 + 0.314 * i,
          0.168 - 0.168 * i,
          0,
          0,
          0.272 - 0.272 * i,
          0.534 - 0.534 * i,
          0.131 + 0.869 * i,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'invert':
        final a = _amount(argument, 1)?.clamp(0.0, 1.0);
        if (a == null) return null;
        final scale = 1 - 2 * a;
        final shift = a * 255;
        return [
          scale, 0, 0, 0, shift, //
          0, scale, 0, 0, shift,
          0, 0, scale, 0, shift,
          0, 0, 0, 1, 0,
        ];
      case 'opacity':
        final a = _amount(argument, 1)?.clamp(0.0, 1.0);
        if (a == null) return null;
        return [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, a, 0];
      case 'hue-rotate':
        final degrees = _angle(argument);
        if (degrees == null) return null;
        final radians = degrees * math.pi / 180;
        final c = math.cos(radians);
        final s = math.sin(radians);
        return [
          0.213 + c * 0.787 - s * 0.213,
          0.715 - c * 0.715 - s * 0.715,
          0.072 - c * 0.072 + s * 0.928,
          0,
          0,
          0.213 - c * 0.213 + s * 0.143,
          0.715 + c * 0.285 + s * 0.140,
          0.072 - c * 0.072 - s * 0.283,
          0,
          0,
          0.213 - c * 0.213 - s * 0.787,
          0.715 - c * 0.715 + s * 0.715,
          0.072 + c * 0.928 + s * 0.072,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
    }
    return null;
  }

  static double? _angle(String text) {
    if (text.isEmpty) return 0;
    final match = RegExp(r'^(-?[\d.]+)(deg|rad|turn|grad)?$').firstMatch(text);
    if (match == null) return null;
    final number = double.tryParse(match.group(1) ?? '');
    if (number == null) return null;
    return switch (match.group(2)) {
      'rad' => number * 180 / math.pi,
      'turn' => number * 360,
      'grad' => number * 0.9,
      _ => number,
    };
  }

  /// `second` applied after `first`, as 4x5 matrices.
  static List<double> _multiply(List<double> second, List<double> first) {
    final out = List<double>.filled(20, 0);
    for (var row = 0; row < 4; row++) {
      for (var column = 0; column < 5; column++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += second[row * 5 + k] * first[k * 5 + column];
        }
        if (column == 4) sum += second[row * 5 + 4];
        out[row * 5 + column] = sum;
      }
    }
    return out;
  }
}
