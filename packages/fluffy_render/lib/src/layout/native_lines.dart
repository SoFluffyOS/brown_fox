import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// How layout reads the height and first baseline of a native paragraph,
/// so lines worked out in Dart can be held to the same numbers.
abstract final class NativeLines {
  /// The baseline of the first line of [paragraph].
  static double baseline(ui.Paragraph paragraph, ui.LineMetrics? first) =>
      switch (first) {
        null => paragraph.alphabeticBaseline,
        final line => line.baseline,
      };

  /// The height of [paragraph] laid out for [script].
  static double height(
    ui.Paragraph paragraph,
    ParagraphScript script,
    ui.LineMetrics? first,
  ) => switch (keepsFraction(script)) {
    true => _exactHeight(paragraph, first, script.lineStrut),
    false => paragraph.height,
  };

  /// Whether the lines of [script] have the fractional height their
  /// `line-height` gives. With `normal`, browsers round the font's ascent and
  /// descent to whole pixels, which is what the engine's lines do already.
  static bool keepsFraction(ParagraphScript script) {
    if (script.hasPlaceholders) return false;
    return lineHeightKeepsFraction(script.blockStyle);
  }

  /// Whether `line-height` of [style] is a number or a length.
  static bool lineHeightKeepsFraction(ComputedStyle style) {
    final kind = style.kindOf(Prop.lineHeight);
    return kind == ValueKind.number || kind == ValueKind.length;
  }

  /// The height of [paragraph] as the sum of its lines' ascent and descent.
  /// The engine rounds every line up or down to a whole pixel, which for a
  /// line height like 1.1em adds a pixel per few lines; browsers keep the
  /// fraction, and over a page the difference is far larger than a pixel.
  /// Boxes inside a line change its height by more than its text does, so
  /// only text lines are measured this way.
  static double _exactHeight(
    ui.Paragraph paragraph,
    ui.LineMetrics? first,
    ({double ascent, double descent})? strut,
  ) {
    final count = paragraph.numberOfLines;
    if (first == null || count == 0) return paragraph.height;
    final firstHeight = _lineHeight(first, strut);
    if (count == 1) return firstHeight;
    final last = paragraph.getLineMetricsAt(count - 1);
    final lastHeight = switch (last) {
      null => firstHeight,
      final line => _lineHeight(line, strut),
    };
    if ((lastHeight - firstHeight).abs() < 0.01) return firstHeight * count;
    var total = firstHeight + lastHeight;
    for (var index = 1; index < count - 1; index++) {
      if (paragraph.getLineMetricsAt(index) case final line?) {
        total += _lineHeight(line, strut);
      }
    }
    return total;
  }

  /// The ascent and descent of [line], each at least the strut's: a line's
  /// metrics hold its runs alone.
  static double _lineHeight(
    ui.LineMetrics line,
    ({double ascent, double descent})? strut,
  ) => extentWithStrut(line.ascent, line.descent, strut);

  /// [ascent] plus [descent], each raised to the strut's where the strut
  /// reaches further. A line of the block's own text measures a hair off its
  /// strut alone, so only a strut taller by more than a tenth of a pixel
  /// counts: it is there for smaller text.
  static double extentWithStrut(
    double ascent,
    double descent,
    ({double ascent, double descent})? strut,
  ) {
    if (strut == null) return ascent + descent;
    final above = switch (strut.ascent > ascent + _metricsSlack) {
      true => strut.ascent,
      false => ascent,
    };
    final below = switch (strut.descent > descent + _metricsSlack) {
      true => strut.descent,
      false => descent,
    };
    return above + below;
  }

  static const double _metricsSlack = 0.1;
}
