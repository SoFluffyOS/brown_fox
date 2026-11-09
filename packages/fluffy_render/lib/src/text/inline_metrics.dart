import 'dart:collection';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/device_units.dart';
import 'package:fluffy_render/src/text/line_spacing.dart';
import 'package:fluffy_render/src/text/upright_text.dart';

/// How far a box reaches above and below the baseline it sits on.
typedef BoxExtent = ({double ascent, double descent});

/// A font at one size as browsers measure lines with it: its ascent,
/// descent and line gap, each rounded to whole pixels.
typedef RoundedFont = ({double ascent, double descent, double lineGap});

/// Lengths as browsers keep them in layout where the device scale does not
/// matter: the text engine shapes and breaks lines in CSS pixels at any
/// scale. What depends on the screen is a document's [DeviceUnits].
abstract final class LayoutUnit {
  /// [px] rounded up to a sixty-fourth of a CSS pixel, as the width of
  /// shaped text is kept: the text engine shapes and breaks lines in CSS
  /// pixels at any device scale, so a width finer than its own would wrap.
  static double ceil(double px) => switch (px.abs() < _noWidth) {
    true => 0,
    false => (px * _css).ceilToDouble() / _css,
  };

  static const double _css = 64;

  /// Below this a width is none: the text engine gives the smallest float,
  /// not 0, as the width of a paragraph that holds nothing wide, such as
  /// an icon that takes its container's width.
  static const double _noWidth = 1e-30;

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
/// are the screen's, [DeviceUnits.scale] of [units] to the CSS pixel.
final class InlineMetrics {
  InlineMetrics(this.units, this._emsOf, [this._drawingEmsOf]);

  /// The pixels of the screen the document is laid out for. What is kept
  /// is measured in them, so it is cleared when their scale changes.
  final DeviceUnits units;

  /// The unrounded metrics of the font [style] names.
  final FontEms Function(ComputedStyle style) _emsOf;

  /// The unrounded metrics of the font that draws [sample], the first
  /// character of [group], in the fonts [style] names, or in the face
  /// `face` where Chrome draws it with that one, and in the fonts emoji
  /// are drawn in when `emoji`: [face] ahead of every family, or the color
  /// emoji font ahead of the fallbacks of other text.
  final FontEms Function(
    ComputedStyle style,
    int group,
    String sample,
    String? face,
    bool emoji,
  )?
  _drawingEmsOf;

  final Map<ComputedStyle, RoundedFont> _fonts = HashMap.identity();
  final Map<ComputedStyle, BoxExtent> _boxes = HashMap.identity();
  final Map<(ComputedStyle, int, String?, bool), BoxExtent?> _usedBoxes = {};

  static const RoundedFont _none = (ascent: 0, descent: 0, lineGap: 0);

  /// Forgets what was measured, for when fonts or the device scale
  /// changed.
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
    bool emoji = false,
  }) {
    final measure = _drawingEmsOf;
    if (measure == null) return null;
    final lineHeightSet = switch (style.kindOf(Prop.lineHeight)) {
      ValueKind.number || ValueKind.length => true,
      _ => false,
    };
    if (lineHeightSet) return null;
    // An emoji is measured in the fonts emoji are drawn in: ⏱️ and ⏱, 🌍
    // and ⌚ are each of one group but not of one font.
    final key = (style, group, face, emoji);
    if (_usedBoxes.containsKey(key)) return _usedBoxes[key];
    final scale = units.scale;
    final size = _sizeAt(style, scale);
    final ems = measure(style, group, sample, face, emoji);
    // Text the style's own font draws adds nothing to its box, however
    // the font is rounded there: Noto Sans CJK, a Korean page's own font,
    // lends its descent a pixel on a screen of two pixels to one, and its
    // own Hangul measured apart did not, which made the line half a pixel
    // taller than Chrome's.
    if (ems == _emsOf(style)) {
      _usedBoxes[key] = null;
      return null;
    }
    var ascent = _whole(ems.ascent * size) / scale;
    var descent = _whole(ems.descent * size) / scale;
    // On a vertical line Chrome centres each font on the central baseline,
    // the odd pixel of its height above it, so the font reaches as far
    // around the central baseline of the text's own font as that.
    if (UprightText.inStyle(style)) {
      final height = ((ascent + descent) * scale).round();
      final lift = centralLift(style);
      ascent = (height - height ~/ 2) / scale + lift;
      descent = (height ~/ 2) / scale - lift;
    }
    final gap = _whole(ems.gap * size) / scale;
    final above = units.splitAbove(gap);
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
    return _fonts[style] ??= _inCss(style);
  }

  RoundedFont _inCss(ComputedStyle style) {
    final scale = units.scale;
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
      switch (scale == 1 && units.scale == 1) {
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
  /// and line gap for `normal`, else the number times the font size
  /// rounded to the nearest sixty-fourth of a pixel, the product cut toward
  /// zero to a sixty-fourth, or the set length rounded to the nearest
  /// sixty-fourth, as Chrome keeps a length and a percentage, which is one
  /// by then.
  double lineHeight(ComputedStyle style) => switch (style.kindOf(
    Prop.lineHeight,
  )) {
    ValueKind.number => units.truncate(
      _single(
        units.round(style.fontSize) * _single(style.numberOf(Prop.lineHeight)),
      ),
    ),
    ValueKind.length => units.round(style.pxOf(Prop.lineHeight)),
    _ => _normal(font(style)),
  };

  /// [value] as a single-precision float, as Chrome multiplies a line
  /// height number: 1.5714285 times 14px is 22px there, not a hair less.
  static double _single(double value) => (_float..[0] = value)[0];

  static final Float32List _float = Float32List(1);

  /// The normal line height of the font of [style], read without keeping
  /// it, so a style still being built may be asked: what `lh` stands for
  /// under `line-height: normal`.
  double normalLineHeight(ComputedStyle style) => _normal(_inCss(style));

  static double _normal(RoundedFont font) =>
      font.ascent + font.descent + font.lineGap;

  /// The inline box of text in [style]: the font's rounded ascent and
  /// descent, with the leading the line height adds split between them.
  BoxExtent box(ComputedStyle style) {
    return _boxes[style] ??= _box(style);
  }

  BoxExtent _box(ComputedStyle style) {
    final rounded = font(style);
    final leading = lineHeight(style) - rounded.ascent - rounded.descent;
    final above = units.splitAbove(leading);
    return (
      ascent: rounded.ascent + above,
      descent: rounded.descent + leading - above,
    );
  }

  /// How far above the alphabetic baseline of text in [style] its central
  /// baseline stands, as Chrome puts it: the font's whole height in pixels
  /// of the screen split in two, the odd pixel above it, so text of an odd
  /// height is centred a whole pixel off its middle, not half a pixel.
  double centralLift(ComputedStyle style) {
    final scale = units.scale;
    final rounded = font(style);
    final ascent = (rounded.ascent * scale).round();
    final height = ascent + (rounded.descent * scale).round();
    return (ascent - (height - height ~/ 2)) / scale;
  }

  /// The content area of text in [style]: its font's rounded ascent and
  /// descent, the height of an inline box's background and of the rects
  /// script reads for text.
  BoxExtent contentArea(ComputedStyle style) {
    final rounded = font(style);
    return (ascent: rounded.ascent, descent: rounded.descent);
  }

  /// The content area of text in [style] drawn [scale] times its size, as
  /// SVG text is in a picture drawn smaller or larger than its user units:
  /// the ascent and descent rounded at the size on the screen, in the
  /// text's own units.
  BoxExtent contentAreaAt(ComputedStyle style, double scale) {
    if (scale == 1 || scale <= 0) return contentArea(style);
    final screen = units.scale * scale;
    final rounded = fontAt(style, screen);
    return (
      ascent: rounded.ascent / screen,
      descent: rounded.descent / screen,
    );
  }
}
