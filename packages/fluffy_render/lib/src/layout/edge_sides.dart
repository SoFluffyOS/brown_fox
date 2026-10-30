import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Finds the inline boxes of a laid-out paragraph whose edges were written
/// for the text around them and that are split over lines.
///
/// An edge written as room in the text is placed as the text is, which puts
/// the edges of a box on one line on the sides Chrome puts them. Chrome puts
/// the start edge of a split box on the side the box starts on, the left
/// for a box that reads from the left, and counts it first where lines
/// break; a box whose text or neighbours read the other way had its edges
/// written the other way round, and only a split box shows it.
abstract final class EdgeSides {
  /// The boxes [paragraph], laid out from [script], splits over lines.
  static Set<int> split(ParagraphScript script, ui.Paragraph paragraph) {
    final suspects = script.edgeSuspects;
    if (suspects.isEmpty) return const {};
    Set<int>? split;
    for (var index = 0; index + 2 < suspects.length; index += 3) {
      final first = paragraph.getLineNumberAt(suspects[index + 1]);
      final last = paragraph.getLineNumberAt(suspects[index + 2]);
      if (first == null || last == null || first == last) continue;
      (split ??= {}).add(suspects[index]);
    }
    return split ?? const {};
  }
}
