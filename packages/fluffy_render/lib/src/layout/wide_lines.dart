import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// The lines of a paragraph with a piece wider than its line box: the
/// paragraph is laid out that much wider, and the text engine aligns every
/// line in the wider width. Chrome aligns each line in the line box, as
/// `text-align` says, and starts a line too wide for it at its start edge,
/// so it overflows at its end: right of the box reading from the left, left
/// of it reading from the right.
abstract final class WideLines {
  /// How far past the line box a line reaches before it is wider.
  static const double _slack = 0.01;

  /// The side `text-align` puts the lines of [script] on, as [paragraph]
  /// laid them out: [ui.TextAlign.left], [ui.TextAlign.right] or
  /// [ui.TextAlign.center]; `null` when the paragraph is no wider than its
  /// line box and no line is, or its lines are justified or cut to fit.
  static ui.TextAlign? sideOf(ParagraphScript script, ui.Paragraph paragraph) {
    final box = script.lineWidth;
    if (!box.isFinite || script.cutsOverflow) return null;
    final wider =
        paragraph.width > box + _slack || paragraph.longestLine > box + _slack;
    if (!wider) return null;
    return switch (TextStyleBuilder.textAlign(script.blockStyle.textAlign)) {
      ui.TextAlign.justify => null,
      final side => side,
    };
  }

  /// Adds to [perLine] how far each line of [paragraph] moves from where
  /// the text engine put it to where [side] puts it in the line box of
  /// [script] (see [LinePlan.perLine]). The lines of a block reading from
  /// the right start as far left of the box as the paragraph is wider
  /// (see `BlockLayouter`), which the move takes back. The run is moved back
  /// by its glyph shift (see [ParagraphScript.glyphShift]), so each line
  /// stands that much further along here.
  static void shift(
    ParagraphScript script,
    ui.Paragraph paragraph,
    Float64List perLine,
    ui.TextAlign side,
  ) {
    final box = script.lineWidth;
    final fromRight = script.blockStyle.keywordOf(Prop.direction) == Kw.rtl;
    final origin =
        script.glyphShift +
        switch (fromRight && paragraph.width > box) {
          true => paragraph.width - box,
          false => 0.0,
        };
    final count = paragraph.numberOfLines;
    for (var line = 0; line < count && line * 2 < perLine.length; line++) {
      final metrics = paragraph.getLineMetricsAt(line);
      if (metrics == null) continue;
      final room = box - metrics.width;
      final left = switch (side) {
        _ when room < -_slack => switch (fromRight) {
          true => room,
          false => 0.0,
        },
        ui.TextAlign.right => room,
        ui.TextAlign.center => room / 2,
        _ => 0.0,
      };
      perLine[line * 2] += origin + left - metrics.left;
    }
  }
}
