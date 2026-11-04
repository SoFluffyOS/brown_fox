import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

/// One function of a `filter` chain, in the order it applies.
sealed class FilterStep {
  const FilterStep();
}

/// `blur()`: a Gaussian blur with [sigma] as its standard deviation.
final class BlurStep extends FilterStep {
  const BlurStep(this.sigma);

  final double sigma;
}

/// A color function, as a 4x5 matrix in `ColorFilter.matrix` layout.
final class MatrixStep extends FilterStep {
  const MatrixStep(this.matrix);

  final List<double> matrix;
}

/// `drop-shadow()`: the alpha of what is drawn, in [color] (`null` for
/// `currentcolor`), moved by [dx], [dy] and blurred under it. Chrome takes
/// [blur] as the standard deviation, where `box-shadow` and `text-shadow`
/// blur by half their radius.
final class ShadowStep extends FilterStep {
  const ShadowStep(this.dx, this.dy, this.blur, this.color);

  final CssValue dx;
  final CssValue dy;
  final CssValue blur;
  final int? color;
}

/// A parsed `filter` value: a blur, and one colour matrix that folds every
/// other function together, or, with a `drop-shadow()` among them, the
/// functions one after the other.
final class FilterEffect {
  const FilterEffect({this.blur = 0, this.matrix, this.steps = const []});

  /// Standard deviation of the Gaussian blur, in pixels.
  final double blur;

  /// A 4x5 colour matrix in `ColorFilter.matrix` layout, or `null`.
  final List<double>? matrix;

  /// The functions in order.
  final List<FilterStep> steps;

  /// Whether a `drop-shadow()` is among the functions: the filter is then
  /// drawn from a recording of what it applies to ([drawThrough]), not as
  /// one layer ([paint]).
  bool get hasShadow => steps.any((step) => step is ShadowStep);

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

  /// Draws [content] onto [canvas] through every function in order, as
  /// Chrome does: a drop shadow is the alpha of what the functions before it
  /// made, in its color, moved and blurred, under that. [px] resolves the
  /// shadows' lengths and [currentColor] is their color when they name none.
  /// [content] recorded at [scale] times its size has its blurs scaled so.
  void drawThrough(
    ui.Canvas canvas,
    ui.Picture content, {
    required double Function(CssValue length) px,
    required int currentColor,
    double scale = 1,
  }) {
    var picture = content;
    for (final step in steps) {
      final recorder = ui.PictureRecorder();
      final target = ui.Canvas(recorder);
      switch (step) {
        case BlurStep(:final sigma):
          target.saveLayer(
            null,
            ui.Paint()..imageFilter = _blurFilter(sigma * scale),
          );
          target
            ..drawPicture(picture)
            ..restore();
        case MatrixStep(:final matrix):
          target.saveLayer(
            null,
            ui.Paint()..colorFilter = ui.ColorFilter.matrix(matrix),
          );
          target
            ..drawPicture(picture)
            ..restore();
        case ShadowStep(:final dx, :final dy, :final blur, :final color):
          final radius = math.max(0.0, px(blur));
          final shadow = ui.Paint()
            ..colorFilter = ui.ColorFilter.mode(
              ui.Color(color ?? currentColor),
              ui.BlendMode.srcIn,
            );
          if (radius > 0) shadow.imageFilter = _blurFilter(radius);
          target
            ..save()
            ..translate(px(dx), px(dy))
            ..saveLayer(null, shadow)
            ..drawPicture(picture)
            ..restore()
            ..restore()
            ..drawPicture(picture);
      }
      final next = recorder.endRecording();
      if (!identical(picture, content)) picture.dispose();
      picture = next;
    }
    canvas.drawPicture(picture);
    if (!identical(picture, content)) picture.dispose();
  }

  static ui.ImageFilter _blurFilter(double sigma) => ui.ImageFilter.blur(
    sigmaX: sigma,
    sigmaY: sigma,
    tileMode: ui.TileMode.decal,
  );

  /// Reads a `filter` value, or `null` for `none` and anything unusable.
  /// `url()` references are skipped.
  static FilterEffect? parse(String text, double fontSize) {
    final value = text.trim().toLowerCase();
    if (value.isEmpty || value == 'none') return null;
    var blur = 0.0;
    List<double>? matrix;
    final steps = <FilterStep>[];
    final pattern = RegExp(r'([a-z-]+)\(([^()]*(?:\([^()]*\)[^()]*)*)\)');
    for (final match in pattern.allMatches(value)) {
      final name = match.group(1) ?? '';
      final argument = (match.group(2) ?? '').trim();
      if (name == 'blur') {
        final sigma = _length(argument, fontSize) ?? 0;
        blur += sigma;
        if (sigma > 0) steps.add(BlurStep(sigma));
        continue;
      }
      if (name == 'drop-shadow') {
        final shadow = _shadow(argument);
        // A spread, or anything else past the color and three lengths,
        // makes the whole value invalid.
        if (shadow == null) return null;
        steps.add(shadow);
        continue;
      }
      final next = _functionMatrix(name, argument);
      if (next == null) continue;
      steps.add(MatrixStep(next));
      matrix = switch (matrix) {
        final current? => _multiply(next, current),
        null => next,
      };
    }
    if (steps.isEmpty) return null;
    return FilterEffect(blur: blur, matrix: matrix, steps: steps);
  }

  static ShadowStep? _shadow(String argument) {
    final lengths = <CssValue>[];
    int? color;
    var colors = 0;
    for (final token in ValueParser.tokens(argument)) {
      final word = token.trim();
      if (word.isEmpty) continue;
      if (ValueParser.length(word) case final length?) {
        if (length.percent != 0) return null;
        lengths.add(length);
        continue;
      }
      colors++;
      if (word == 'currentcolor') continue;
      final parsed = CssColor.parse(word);
      if (parsed == null) return null;
      color = parsed;
    }
    if (lengths.length < 2 || lengths.length > 3 || colors > 1) return null;
    if (lengths.length == 3 && lengths[2].px < 0) return null;
    return ShadowStep(
      lengths[0],
      lengths[1],
      switch (lengths.length) {
        3 => lengths[2],
        _ => const CssValue.px(0),
      },
      color,
    );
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
