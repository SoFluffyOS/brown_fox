import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// `text-align-last`: the last line of a paragraph and each line a forced
/// break ends stand on the side it names rather than where `text-align`
/// puts them. The text engine aligns every line alike, so those lines are
/// moved across from where it put them.
abstract final class LastLineAlign {
  /// The side `text-align-last` of [style] puts last lines on: [Kw.left],
  /// [Kw.right] or [Kw.center]; `null` for `auto`, as `text-align` has
  /// them. For `justify` the start: `LastLineJustify` stretches a line with
  /// spaces to the width, and one with none stands at its start.
  static int? sideOf(ComputedStyle style) {
    final fromRight = style.keywordOf(Prop.direction) == Kw.rtl;
    return switch ((style.keywordOf(Prop.textAlignLast), fromRight)) {
      (Kw.left, _) ||
      (Kw.start || Kw.justify, false) ||
      (Kw.end, true) => Kw.left,
      (Kw.right, _) ||
      (Kw.start || Kw.justify, true) ||
      (Kw.end, false) => Kw.right,
      (Kw.center, _) => Kw.center,
      _ => null,
    };
  }

  /// Adds to [perLine] how far each last line of [paragraph] moves to stand
  /// on [side] of the paragraph's width (see [LinePlan.perLine]): the last
  /// line and each line ending in a line break of the text, `<br>` or a
  /// kept newline. A line as wide as the width or wider stays.
  static void shift(
    ParagraphScript script,
    ui.Paragraph paragraph,
    Float64List perLine,
    int side,
  ) {
    final count = paragraph.numberOfLines;
    if (count == 0) return;
    final lines = <int>{count - 1};
    final text = script.plainText;
    for (var at = 0; at < text.length; at++) {
      if (text.codeUnitAt(at) != _newLine) continue;
      if (paragraph.getLineNumberAt(at) case final line?) lines.add(line);
    }
    final width = paragraph.width;
    // The run is moved back by its glyph shift, so the lines stand that much
    // further along here (see [ParagraphScript.glyphShift]).
    final shift = script.glyphShift;
    for (final line in lines) {
      if (line < 0 || line >= count || line * 2 >= perLine.length) continue;
      final metrics = paragraph.getLineMetricsAt(line);
      if (metrics == null) continue;
      final room = width - metrics.width;
      if (room <= 0) continue;
      final left = switch (side) {
        Kw.right => room,
        Kw.center => room / 2,
        _ => 0.0,
      };
      perLine[line * 2] += shift + left - metrics.left;
    }
  }

  static const int _newLine = 0x0A;
}
