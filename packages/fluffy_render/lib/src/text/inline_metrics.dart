import 'dart:collection';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/line_spacing.dart';

/// How far a box reaches above and below the baseline it sits on.
typedef BoxExtent = ({double ascent, double descent});

/// A font at one size as browsers measure lines with it: its ascent,
/// descent and line gap, each rounded to whole pixels.
typedef RoundedFont = ({double ascent, double descent, double lineGap});

/// Lengths as browsers keep them in layout: whole sixty-fourths of a pixel
/// of the screen, which Chrome lays out in.
abstract final class LayoutUnit {
  static double _scale = 64;
  static double _device = 1;

  /// How many pixels of the screen one CSS pixel takes in the layout under
  /// way. The layout engine sets it before each pass, so lengths are kept
  /// and fonts rounded in the pixels of the screen it lays out for.
  static double get deviceScale => _device;
  static set deviceScale(double value) {
    if (value <= 0) return;
    _device = value;
    _scale = 64 * value;
  }

  /// [px] rounded to a whole pixel of the screen, halves up.
  static double whole(double px) =>
      (px * _device + 0.5).floorToDouble() / _device;

  /// [px] cut down to a whole pixel of the screen.
  static double floorWhole(double px) =>
      (px * _device).floorToDouble() / _device;

  /// [px] raised to a whole pixel of the screen.
  static double ceilWhole(double px) => (px * _device).ceilToDouble() / _device;

  /// [px] cut to a sixty-fourth toward zero, as a length becomes one.
  static double truncate(double px) =>
      (px * _scale).truncateToDouble() / _scale;

  /// [px] rounded to the nearest sixty-fourth, halves away from zero.
  static double round(double px) => (px * _scale).roundToDouble() / _scale;

  /// Half of [px] in sixty-fourths, the odd one dropped, as a length is
  /// halved.
  static double half(double px) => (px * _scale).round() ~/ 2 / _scale;

  /// [px] rounded up to a sixty-fourth of a CSS pixel, as the width of
  /// shaped text is kept: the text engine shapes and breaks lines in CSS
  /// pixels at any device scale, so a width finer than its own would wrap.
  static double ceil(double px) => (px * _css).ceilToDouble() / _css;

  static const double _css = 64;

  /// How far a width summed in Dart from shaped words may lie from the sum
  /// the text engine makes of the same advances in single precision.
  static const double sumNoise = 1 / 4096;

  /// A width summed in Dart rounded up to a sixty-fourth as the text engine's
  /// own sum would be, or `null` when it lies too close to a sixty-fourth
  /// to tell which way that sum rounds. A sum on a sixty-fourth is exact in
  /// both and kept.
  static double? ceilSum(double px) {
    final units = px * _css;
    final nearest = units.roundToDouble();
    if (units == nearest) return px;
    if ((units - nearest).abs() < sumNoise * _css) return null;
    return units.ceilToDouble() / _css;
  }
}

/// The inline boxes lines are made of, measured as Chrome measures them: a
/// font's ascent and descent rounded to whole pixels, the line height kept
/// in sixty-fourths of a pixel, and what the line height adds split with the
/// half above rounded down to a whole pixel and the rest below. The pixels
/// are the screen's, [LayoutUnit.deviceScale] to the CSS pixel.
final class InlineMetrics {
  InlineMetrics(this._emsOf, [this._drawingEmsOf]);

  /// The unrounded metrics of the font [style] names.
  final FontEms Function(ComputedStyle style) _emsOf;

  /// The unrounded metrics of the font that draws [sample], the first
  /// character of [group], in the fonts [style] names, or in the face
  /// `face` where Chrome draws it with that one.
  final FontEms Function(
    ComputedStyle style,
    int group,
    String sample,
    String? face,
  )?
  _drawingEmsOf;

  final Map<ComputedStyle, RoundedFont> _fonts = HashMap.identity();
  final Map<ComputedStyle, BoxExtent> _boxes = HashMap.identity();
  final Map<(ComputedStyle, int, String?), BoxExtent?> _usedBoxes = {};

  static const RoundedFont _none = (ascent: 0, descent: 0, lineGap: 0);

  /// The device scale what is kept was measured at.
  var _scale = 1.0;

  /// Forgets what was measured at another device scale than the layout's.
  void _follow() {
    if (_scale == LayoutUnit.deviceScale) return;
    clear();
    _scale = LayoutUnit.deviceScale;
  }

  /// Forgets what was measured, for when fonts changed.
  void clear() {
    _fonts.clear();
    _boxes.clear();
    _usedBoxes.clear();
  }

  /// Whether text with the code unit [unit] in it may be drawn by another
  /// font than the one its style names: anything past the Latin letters
  /// every text font has.
  static bool mayFallBack(int unit) => unit >= 0x0300;

  /// The group of characters around [codePoint] that one font draws, as far
  /// as lines are concerned: a block of 128, or the whole of the
  /// ideographs, kana and hangul a CJK font draws.
  static int groupOf(int codePoint) => switch (codePoint) {
    >= 0x2E80 && < 0xA000 => 0x2E80,
    >= 0xAC00 && < 0xD7B0 => 0xAC00,
    >= 0xF900 && < 0xFB00 => 0x2E80,
    >= 0xFF00 && < 0xFFF0 => 0x2E80,
    >= 0x20000 && < 0x40000 => 0x2E80,
    _ => codePoint & ~0x7F,
  };

  /// What text in [style] whose character [sample] another font draws adds
  /// to its inline box with `line-height: normal`, as Chrome adds the fonts
  /// it used: that font's rounded ascent and descent, each with its half of
  /// the font's rounded line gap, or `null` when the box already reaches as
  /// far.
  BoxExtent? usedFontBox(
    ComputedStyle style,
    int group,
    String sample, {
    String? face,
  }) {
    final measure = _drawingEmsOf;
    if (measure == null) return null;
    final lineHeightSet = switch (style.kindOf(Prop.lineHeight)) {
      ValueKind.number || ValueKind.length => true,
      _ => false,
    };
    if (lineHeightSet) return null;
    _follow();
    final key = (style, group, face);
    if (_usedBoxes.containsKey(key)) return _usedBoxes[key];
    final scale = _scale;
    final size = _sizeAt(style, scale);
    final ems = measure(style, group, sample, face);
    final ascent = _whole(ems.ascent * size) / scale;
    final descent = _whole(ems.descent * size) / scale;
    final gap = _whole(ems.gap * size) / scale;
    final above = splitAbove(gap);
    final used = (ascent: ascent + above, descent: descent + gap - above);
    final own = box(style);
    final reaches = used.ascent > own.ascent || used.descent > own.descent;
    final result = switch (reaches) {
      true => used,
      false => null,
    };
    if (_usedBoxes.length > 4096) _usedBoxes.clear();
    _usedBoxes[key] = result;
    return result;
  }

  /// The ascent, descent and line gap of the font of [style], each rounded
  /// to whole pixels of the screen, in CSS pixels.
  RoundedFont font(ComputedStyle style) {
    _follow();
    return _fonts[style] ??= _inCss(style);
  }

  RoundedFont _inCss(ComputedStyle style) {
    final scale = _scale;
    final rounded = _round(style, scale);
    if (scale == 1) return rounded;
    return (
      ascent: rounded.ascent / scale,
      descent: rounded.descent / scale,
      lineGap: rounded.lineGap / scale,
    );
  }

  /// The rounded ascent, descent and line gap of the font of [style] drawn
  /// [scale] times its size, as on a screen of that many pixels to one, in
  /// that screen's pixels.
  RoundedFont fontAt(ComputedStyle style, double scale) =>
      switch (scale == 1 && LayoutUnit.deviceScale == 1) {
        true => font(style),
        false => _round(style, scale),
      };

  RoundedFont _round(ComputedStyle style, double scale) {
    final size = _sizeAt(style, scale);
    if (size <= 0) return _none;
    final ems = _emsOf(style);
    final ascent = _whole(ems.ascent * size);
    final descent = _whole(ems.descent * size);
    // On a screen finer than CSS pixels Chrome on Linux places glyphs at
    // fractions of a pixel, and a descent rounded down borrows a pixel from
    // the ascent, so the glyphs below the baseline are not cut.
    final borrows = scale > 1 && descent < ems.descent * size && ascent >= 1;
    return (
      ascent: switch (borrows) {
        true => ascent - 1,
        false => ascent,
      },
      descent: switch (borrows) {
        true => descent + 1,
        false => descent,
      },
      lineGap: _whole(ems.gap * size),
    );
  }

  static double _whole(double px) => (px + 0.5).floorToDouble();

  /// The font size of [style] on a screen [scale] pixels to the CSS pixel,
  /// cut to a sixty-fourth of a pixel as the font engine takes a size.
  static double _sizeAt(ComputedStyle style, double scale) =>
      (style.fontSize * scale * 64).truncateToDouble() / 64;

  /// The used line height of [style]: the font's rounded ascent, descent
  /// and line gap for `normal`, else the number times the font size cut
  /// toward zero to a sixty-fourth of a pixel, or the set length rounded to
  /// the nearest sixty-fourth, as Chrome keeps a length and a percentage,
  /// which is one by then.
  double lineHeight(ComputedStyle style) =>
      switch (style.kindOf(Prop.lineHeight)) {
        ValueKind.number => LayoutUnit.truncate(
          LayoutUnit.truncate(style.fontSize) * style.numberOf(Prop.lineHeight),
        ),
        ValueKind.length => LayoutUnit.round(style.pxOf(Prop.lineHeight)),
        _ => _normal(font(style)),
      };

  static double _normal(RoundedFont font) =>
      font.ascent + font.descent + font.lineGap;

  /// The inline box of text in [style]: the font's rounded ascent and
  /// descent, with the leading the line height adds split between them.
  BoxExtent box(ComputedStyle style) {
    _follow();
    return _boxes[style] ??= _box(style);
  }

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
  /// sixty-fourths, rounded down to a whole pixel of the screen.
  static double splitAbove(double leading) {
    final scale = LayoutUnit.deviceScale;
    final units = (leading * scale * 64).round();
    return ((units ~/ 2) / 64).floorToDouble() / scale;
  }

  /// The content area of text in [style]: its font's rounded ascent and
  /// descent, the height of an inline box's background and of the rects
  /// script reads for text.
  BoxExtent contentArea(ComputedStyle style) {
    final rounded = font(style);
    return (ascent: rounded.ascent, descent: rounded.descent);
  }
}
