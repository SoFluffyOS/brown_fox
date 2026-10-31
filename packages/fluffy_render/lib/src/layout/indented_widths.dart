import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/inline_builder.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/line_indents.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// The min-content and max-content widths of a run of inline nodes whose
/// lines `text-indent` moves, as Chrome counts them: the widest line laid
/// out unwrapped with its indent, and the widest word, the first with the
/// first line's indent, every line standing as far in as the indents put
/// the paragraph.
abstract final class IndentedWidths {
  /// The widths of [items] in [block] with [indents], from [plain], their
  /// widths without.
  static (double, double) of(
    LayoutEngine engine,
    int block,
    List<int> items,
    LineIndents indents,
    (double, double) plain,
  ) {
    final builder = InlineBuilder(
      engine,
      blockNode: block,
      width: _unbounded,
      mode: AtomicMode.measure,
      indent: indents.first,
      breakIndent: indents.afterBreak,
      items: items,
    )..addAll(items);
    if (!builder.hasContent) return plain;
    final script = builder.finish();
    engine.measuredParagraphs++;
    final paragraph = script.build()
      ..layout(const ui.ParagraphConstraints(width: _unbounded));
    try {
      // The text engine raises a paragraph's widest line to its widest
      // word, which a line pulled back by a negative indent is narrower
      // than; Chrome does not.
      final pulled = indents.first < 0 || indents.afterBreak < 0;
      final longest = LayoutUnit.ceil(switch (pulled) {
        true => paragraph.longestLine,
        false => paragraph.maxIntrinsicWidth,
      });
      final (first, rest) = _words(paragraph, script.plainText);
      final (least, _) = plain;
      // The widest word, unless that is the first.
      final others = switch (first + _slack < least) {
        true => least,
        false => rest,
      };
      final narrowest = math.max(others, first + indents.first);
      return (
        math.max(0.0, narrowest + indents.shift),
        math.max(0.0, longest + indents.shift),
      );
    } finally {
      paragraph.dispose();
    }
  }

  static const double _unbounded = 100000;

  /// How far apart two widths of one word may be measured, a word's own
  /// and the paragraph's rounded up to a sixty-fourth.
  static const double _slack = 1 / 32;

  /// The width of the first word of [text], laid out in [paragraph], and of
  /// the widest of the others; a word is what lies between spaces and line
  /// breaks, the indent's spacer before it left out.
  static (double, double) _words(ui.Paragraph paragraph, String text) {
    var first = -1.0;
    var rest = 0.0;
    var start = 0;
    for (var at = 0; at <= text.length; at++) {
      final ends =
          at == text.length ||
          switch (text.codeUnitAt(at)) {
            0x20 || 0x0A || 0x200B || 0xFFFC => true,
            _ => false,
          };
      if (!ends) continue;
      if (at > start) {
        final boxes = paragraph.getBoxesForRange(start, at);
        if (boxes.isNotEmpty) {
          final left = boxes.map((box) => box.left).reduce(math.min);
          final right = boxes.map((box) => box.right).reduce(math.max);
          final width = right - left;
          if (first >= 0) rest = math.max(rest, width);
          if (first < 0) first = width;
        }
      }
      start = at + 1;
    }
    return (math.max(first, 0.0), rest);
  }
}
