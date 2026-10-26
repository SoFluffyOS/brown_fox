import 'dart:collection';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/line_spacing.dart';

/// How far a box reaches above and below the baseline it sits on.
typedef BoxExtent = ({double ascent, double descent});

/// A font at one size as browsers measure lines with it: its ascent,
/// descent and line gap, each rounded to whole pixels.
typedef RoundedFont = ({double ascent, double descent, double lineGap});

/// Lengths as browsers keep them in layout: whole sixty-fourths of a pixel.
abstract final class LayoutUnit {
  static const double _scale = 64;

  /// [px] cut to a sixty-fourth toward zero, as a length becomes one.
  static double truncate(double px) =>
      (px * _scale).truncateToDouble() / _scale;

  /// [px] rounded to the nearest sixty-fourth, halves away from zero.
  static double round(double px) => (px * _scale).roundToDouble() / _scale;

  /// [px] rounded up to a sixty-fourth, as the width of shaped text is
  /// kept.
  static double ceil(double px) => (px * _scale).ceilToDouble() / _scale;

  /// How far a width summed in Dart from shaped words may lie from the sum
  /// the text engine makes of the same advances in single precision.
  static const double sumNoise = 1 / 4096;

  /// A width summed in Dart rounded up to a sixty-fourth as the text engine's
  /// own sum would be, or `null` when it lies too close to a sixty-fourth
  /// to tell which way that sum rounds. A sum on a sixty-fourth is exact in
  /// both and kept.
  static double? ceilSum(double px) {
    final units = px * _scale;
    final nearest = units.roundToDouble();
    if (units == nearest) return px;
    if ((units - nearest).abs() < sumNoise * _scale) return null;
    return units.ceilToDouble() / _scale;
  }
}

/// The inline boxes lines are made of, measured as Chrome measures them: a
/// font's ascent and descent rounded to whole pixels, the line height kept
/// in sixty-fourths of a pixel, and what the line height adds split with the
/// half above rounded down to a whole pixel and the rest below.
final class InlineMetrics {
  InlineMetrics(this._emsOf);

  /// The unrounded metrics of the font [style] names.
  final FontEms Function(ComputedStyle style) _emsOf;

  final Map<ComputedStyle, RoundedFont> _fonts = HashMap.identity();
  final Map<ComputedStyle, BoxExtent> _boxes = HashMap.identity();

  static const RoundedFont _none = (ascent: 0, descent: 0, lineGap: 0);

  /// Forgets what was measured, for when fonts changed.
  void clear() {
    _fonts.clear();
    _boxes.clear();
  }

  /// The rounded ascent, descent and line gap of the font of [style].
  RoundedFont font(ComputedStyle style) => _fonts[style] ??= _round(style);

  RoundedFont _round(ComputedStyle style) {
    final size = style.fontSize;
    if (size <= 0) return _none;
    final ems = _emsOf(style);
    return (
      ascent: _whole(ems.ascent * size),
      descent: _whole(ems.descent * size),
      lineGap: _whole(ems.gap * size),
    );
  }

  static double _whole(double px) => (px + 0.5).floorToDouble();

  /// The used line height of [style]: the font's rounded ascent, descent
  /// and line gap for `normal`, else the set length or number times the
  /// font size, in sixty-fourths of a pixel cut toward zero.
  double lineHeight(ComputedStyle style) =>
      switch (style.kindOf(Prop.lineHeight)) {
        ValueKind.number => LayoutUnit.truncate(
          LayoutUnit.truncate(style.fontSize) * style.numberOf(Prop.lineHeight),
        ),
        ValueKind.length => LayoutUnit.truncate(style.pxOf(Prop.lineHeight)),
        _ => _normal(font(style)),
      };

  static double _normal(RoundedFont font) =>
      font.ascent + font.descent + font.lineGap;

  /// The inline box of text in [style]: the font's rounded ascent and
  /// descent, with the leading the line height adds split between them.
  BoxExtent box(ComputedStyle style) => _boxes[style] ??= _box(style);

  BoxExtent _box(ComputedStyle style) {
    final rounded = font(style);
    final leading = lineHeight(style) - rounded.ascent - rounded.descent;
    final above = splitAbove(leading);
    return (
      ascent: rounded.ascent + above,
      descent: rounded.descent + leading - above,
    );
  }

  /// The part of [leading] that goes above the text: half of it in
  /// sixty-fourths, rounded down to a whole pixel.
  static double splitAbove(double leading) {
    final units = (leading * 64).round();
    return ((units ~/ 2) / 64).floorToDouble();
  }

  /// The content area of text in [style]: its font's rounded ascent and
  /// descent, the height of an inline box's background and of the rects
  /// script reads for text.
  BoxExtent contentArea(ComputedStyle style) {
    final rounded = font(style);
    return (ascent: rounded.ascent, descent: rounded.descent);
  }
}
