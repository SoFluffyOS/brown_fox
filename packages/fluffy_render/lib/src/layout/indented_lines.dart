import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/long_word_lines.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// Lines for a paragraph that starts with a `text-indent` its first box or
/// word does not fit beside: the text engine breaks after the indent's
/// spacer as after any placeholder and leaves the first line empty, where
/// Chrome has no break there and lets the first piece overflow the line.
///
/// The paragraph is laid out as wide as the indent and the piece, with each
/// later line forced to end at the space it ends at when the paragraph is
/// laid out at its width, so only the first line reaches past it.
abstract final class IndentedLines {
  static const int _space = 0x20;
  static const int _newLine = 0x0A;
  static const int _lineSeparator = 0x2028;

  /// [paragraph], laid out [width] wide, with its first piece kept beside
  /// the indent, and the width it is laid out at; `null` when its first line
  /// holds more than the indent, or the lines cannot be forced so. The
  /// breaks forced are added to the script's.
  static ({ui.Paragraph paragraph, double layoutWidth})? kept(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    final indent = script.leadingIndent;
    if (indent <= 0 || paragraph.numberOfLines < 2) return null;
    if (paragraph.getLineBoundary(const ui.TextPosition(offset: 0)).end > 1) {
      return null;
    }
    final style = script.blockStyle;
    if (script.floatPlan != null || script.clampLines > 0) return null;
    if (style.keywordOf(Prop.direction) == Kw.rtl) return null;
    if (!LongWordLines.handles(style)) return null;
    final units = Uint16List.fromList(script.plainText.codeUnits);
    final end = _pieceEnd(units, script.boxOffsets);
    if (end < 0) return null;
    // The piece stands whole on the second line.
    final secondEnd = paragraph
        .getLineBoundary(const ui.TextPosition(offset: 1))
        .end;
    if (secondEnd < end) return null;
    var piece = 0.0;
    for (final box in paragraph.getBoxesForRange(1, end)) {
      piece += box.right - box.left;
    }
    final layoutWidth = LayoutUnit.ceil(indent + piece);
    if (layoutWidth <= width) return null;
    final forced = {
      for (final offset in script.forcedBreaks)
        offset: script.breakUnitAt(offset),
    };
    if (end == units.length) {
      final alone = script.build(rewritten: forced)
        ..layout(ui.ParagraphConstraints(width: layoutWidth));
      if (alone.numberOfLines == 1) {
        return (paragraph: alone, layoutWidth: layoutWidth);
      }
      alone.dispose();
      return null;
    }
    // Lines after the first are only forced where text starts at the line's
    // start edge: elsewhere each would be placed in the wider line.
    final startAligned =
        TextStyleBuilder.textAlign(style.textAlign) == ui.TextAlign.left;
    if (!startAligned) return null;
    final breaks = <int, int>{if (units[end] == _space) end: _newLine};
    units[end] = _newLine;
    for (final offset in forced.keys) {
      units[offset] = _newLine;
    }
    final trial = script.build(
      rewritten: {...forced, ...breaks},
      emptied: const {0},
    )..layout(ui.ParagraphConstraints(width: width));
    LongWordLines.forceLineEnds(trial, units, breaks);
    final lines = trial.numberOfLines;
    trial.dispose();
    final laid = script.build(rewritten: {...forced, ...breaks})
      ..layout(ui.ParagraphConstraints(width: layoutWidth));
    final firstEnd = laid.getLineBoundary(const ui.TextPosition(offset: 0)).end;
    if (laid.numberOfLines != lines || firstEnd < end || firstEnd > end + 1) {
      laid.dispose();
      return null;
    }
    script.forcedBreaks = {...script.forcedBreaks, ...breaks.keys}.toList()
      ..sort();
    return (paragraph: laid, layoutWidth: layoutWidth);
  }

  /// Where the first piece after the indent at offset 0 of [units] ends: a
  /// box, at [boxes], or a word with no box and no letter of a script that
  /// breaks between its letters, followed by a space, a line break or the
  /// end; -1 when there is no such piece.
  static int _pieceEnd(Uint16List units, Set<int> boxes) {
    var at = 1;
    if (at >= units.length) return -1;
    if (boxes.contains(at)) {
      at++;
    } else {
      while (at < units.length && !_ends(units[at])) {
        if (!_inWord(units[at])) return -1;
        at++;
      }
      if (at == 1) return -1;
    }
    if (at < units.length && !_ends(units[at])) return -1;
    return at;
  }

  static bool _ends(int unit) =>
      unit == _space || unit == _newLine || unit == _lineSeparator;

  /// Whether [unit] holds its word together: not a box or spacer, a letter
  /// of a script that breaks between letters, or a mark a line may break
  /// after.
  static bool _inWord(int unit) {
    if (unit >= 0x2E80) return false;
    return switch (unit) {
      0x09 || 0x21 || 0x2D || 0x2F || 0x3F || 0x7C || 0xAD => false,
      >= 0x2010 && <= 0x2014 => false,
      0x200B => false,
      _ => true,
    };
  }
}
