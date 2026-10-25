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
    true => _exactHeight(paragraph, first),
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
  static double _exactHeight(ui.Paragraph paragraph, ui.LineMetrics? first) {
    final count = paragraph.numberOfLines;
    if (first == null || count == 0) return paragraph.height;
    final firstHeight = first.ascent + first.descent;
    if (count == 1) return firstHeight;
    final last = paragraph.getLineMetricsAt(count - 1);
    final lastHeight = switch (last) {
      null => firstHeight,
      final line => line.ascent + line.descent,
    };
    if ((lastHeight - firstHeight).abs() < 0.01) return firstHeight * count;
    var total = firstHeight + lastHeight;
    for (var index = 1; index < count - 1; index++) {
      if (paragraph.getLineMetricsAt(index) case final line?) {
        total += line.ascent + line.descent;
      }
    }
    return total;
  }
}
