import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Draws the glyphs a paragraph of vertical lines sets upright, which the
/// paragraph holds unseen: the glyphs of each stretch on one line as a
/// column, one glyph a line, each line as tall as a glyph advances down
/// the line, turned a quarter turn back so the glyphs stand upright once
/// the turned frame is drawn turned.
abstract final class UprightGlyphs {
  /// Draws the upright glyphs of [script], whose paragraph [paragraph] is
  /// drawn with its top left at [left], [top].
  static void paint(
    ui.Canvas canvas,
    ui.Paragraph paragraph,
    ParagraphScript script,
    double left,
    double top,
  ) {
    final boxes = script.styles.freshBoxes;
    for (final stretch in script.uprights) {
      final font = boxes.font(stretch.style);
      if (stretch.combined) {
        _paintCombined(canvas, paragraph, script, stretch, left, top);
        continue;
      }
      final cell = stretch.advance + stretch.style.letterSpacing;
      var at = 0;
      for (final box in paragraph.getBoxesForRange(
        stretch.start,
        stretch.end,
      )) {
        if (at >= stretch.text.length) break;
        final width = box.right - box.left;
        final count = math.max(1, (width / cell).round());
        final column = StringBuffer();
        for (
          var glyph = 0;
          glyph < count && at < stretch.text.length;
          glyph++
        ) {
          final (_, length) = ParagraphScript.codePointAt(stretch.text, at);
          if (glyph > 0) column.write('\n');
          column.write(stretch.text.substring(at, at + length));
          at += length;
        }
        final line = paragraph.getLineNumberAt(stretch.start + at - 1) ?? 0;
        final baseline = switch (paragraph.getLineMetricsAt(line)) {
          final metrics? => metrics.baseline,
          null => box.bottom,
        };
        _drawColumn(
          canvas,
          script,
          stretch,
          column.toString(),
          left + box.left,
          top + baseline - font.ascent,
          top + baseline + font.descent,
          width / count,
        );
      }
    }
  }

  /// Draws text of `text-combine-upright` across its line, in the room of
  /// one upright glyph, squeezed to an em when wider.
  static void _paintCombined(
    ui.Canvas canvas,
    ui.Paragraph paragraph,
    ParagraphScript script,
    UprightStretch stretch,
    double left,
    double top,
  ) {
    final boxes = paragraph.getBoxesForRange(stretch.start, stretch.start + 1);
    if (boxes.isEmpty) return;
    final box = boxes.first;
    final line = paragraph.getLineNumberAt(stretch.start) ?? 0;
    final baseline = switch (paragraph.getLineMetricsAt(line)) {
      final metrics? => metrics.baseline,
      null => box.bottom,
    };
    final style = stretch.style;
    final font = script.styles.freshBoxes.font(style);
    final fit = script.styles.combined.fit(style, stretch.text);
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
          )
          ..pushStyle(
            script.styles.textStyle(
              style,
              decorated: false,
              fontFeatures: fit.features,
            ),
          )
          ..addText(stretch.text);
    final text = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final width = fit.width;
    final em = stretch.advance;
    final squeeze = switch (width > em && width > 0) {
      true => em / width,
      false => 1.0,
    };
    final thickness = font.ascent + font.descent;
    // The middle of the text's em box at the middle of the room, which is
    // halfway between the font's ascent and descent across the line.
    final textMiddle =
        text.alphabeticBaseline - (font.ascent - font.descent) / 2;
    canvas
      ..save()
      ..translate(left + box.left, top + baseline + font.descent)
      ..rotate(-math.pi / 2)
      ..translate((thickness - width * squeeze) / 2, em / 2 - textMiddle)
      ..scale(squeeze, 1)
      ..drawParagraph(text, ui.Offset.zero)
      ..restore();
    text.dispose();
  }

  static void _drawColumn(
    ui.Canvas canvas,
    ParagraphScript script,
    UprightStretch stretch,
    String column,
    double left,
    double top,
    double bottom,
    double advance,
  ) {
    final upright = script.styles.upright;
    final builder = ui.ParagraphBuilder(upright.column(stretch.style, advance))
      ..pushStyle(upright.glyphs(stretch.style))
      ..addText(column);
    final glyphs = builder.build()
      ..layout(ui.ParagraphConstraints(width: bottom - top));
    // Turned back a quarter, the column's lines run along the line and its
    // width across it.
    canvas
      ..save()
      ..translate(left, bottom)
      ..rotate(-math.pi / 2)
      ..drawParagraph(glyphs, ui.Offset.zero)
      ..restore();
    glyphs.dispose();
  }
}
