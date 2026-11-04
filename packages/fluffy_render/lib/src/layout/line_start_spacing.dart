import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Lines that start with a glyph drawn with other letter spacing than the
/// paragraph's first. The text engine puts half the letter spacing of a
/// line's first glyph before the line, boxes passed over, where Chrome puts
/// all of it after each glyph; the run is moved back by the first line's
/// half, so a line whose first glyph has other spacing, as an underlined
/// separator under word spacing or text of a span with its own letter
/// spacing, is moved by the difference.
abstract final class LineStartSpacing {
  /// Whether the lines of [script] may start with glyphs of other spacing.
  static bool mayDiffer(ParagraphScript script) => script.spacesGlyphs;

  /// Adds to [perLine] how far each line of [paragraph] moves (see
  /// [LinePlan.perLine]).
  static void shift(
    ParagraphScript script,
    ui.Paragraph paragraph,
    Float64List perLine,
  ) {
    final count = paragraph.numberOfLines;
    final end = script.length;
    if (count < 2 || end == 0) return;
    var start = 0;
    var next = _startOf(paragraph, 1, end);
    final first = script.firstGlyphSpacing(start, next);
    for (var line = 1; line < count && line * 2 < perLine.length; line++) {
      start = next;
      next = switch (line + 1 < count) {
        true => _startOf(paragraph, line + 1, end),
        false => end,
      };
      final spacing = script.firstGlyphSpacing(start, next);
      if (spacing == first) continue;
      perLine[line * 2] += (first - spacing) / 2;
    }
  }

  /// The first offset on [line] or a later one.
  static int _startOf(ui.Paragraph paragraph, int line, int end) {
    var low = 0;
    var high = end;
    while (low < high) {
      final middle = (low + high) >> 1;
      final at = paragraph.getLineNumberAt(middle) ?? line;
      if (at < line) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return low;
  }
}
