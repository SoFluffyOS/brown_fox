import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

/// Where the out-of-flow boxes met in a paragraph's text would stand had
/// they been in flow, as Chrome puts them: an inline-level box on the line
/// it is met on, where the text before it ends, reading as the text around
/// it reads; a block-level one at the start of the line after the content
/// before it, or of its own line when nothing comes before it there.
abstract final class StaticPoints {
  /// How far past where it was noted a box is looked for, past the edges of
  /// inline boxes written there.
  static const int _search = 4;

  /// Records in [run] where each out-of-flow box of [paragraph] stands,
  /// [blockLevel] telling the boxes that were blocks before they were taken
  /// out of flow.
  static void record(
    InlineRun run,
    LaidParagraph paragraph,
    bool Function(int node) blockLevel,
  ) {
    final script = paragraph.script;
    final nodes = script.outOfFlowElements;
    final notes = script.outOfFlowNotes;
    final readsRight = script.readsRight;
    final collapses = switch (script.blockStyle.whiteSpace) {
      Kw.pre || Kw.preWrap || Kw.breakSpaces => false,
      _ => true,
    };
    final lineCount = math.min(
      paragraph.numberOfLines,
      paragraph.lines.count,
    );
    for (var index = 0; index < nodes.length; index++) {
      final node = nodes[index];
      final at = _offset(
        paragraph.text,
        notes[index * 3],
        notes[index * 3 + 1],
        hasSpace: notes[index * 3 + 2] == 1,
      );
      final line = _lineOf(paragraph, at, lineCount);
      // Breaks that end the text write no line of their own: a box after
      // them starts the line below the last.
      final belowLast =
          line >= 0 && _unwritten(paragraph.text, at, notes[index * 3 + 1]);
      if (belowLast) {
        run.outOfFlow.add(node);
        run.outOfFlowOffsets
          ..add(_startEdge(run, readsRight))
          ..add(paragraph.lines.topOf(line) + paragraph.lines.heightOf(line));
        run.outOfFlowReadsRight.add(readsRight);
        continue;
      }
      if (line < 0) {
        run.outOfFlow.add(node);
        run.outOfFlowOffsets
          ..add(_startEdge(run, readsRight))
          ..add(0);
        run.outOfFlowReadsRight.add(readsRight);
        continue;
      }
      final before = _glyphBefore(paragraph, at, line);
      final top = paragraph.lines.topOf(line);
      if (blockLevel(node)) {
        final y = switch (before) {
          null => top,
          _ => top + paragraph.lines.heightOf(line),
        };
        run.outOfFlow.add(node);
        run.outOfFlowOffsets
          ..add(_startEdge(run, readsRight))
          ..add(y);
        run.outOfFlowReadsRight.add(readsRight);
        continue;
      }
      final after = _glyphAfter(paragraph, at, line);
      // Spaces that end a line are taken out of it where spaces collapse,
      // so a box after them stands where the line's text ends.
      final content = switch (after == null && collapses) {
        true => _beforeSpaces(paragraph.text, at),
        false => at,
      };
      final ended = switch (content == at) {
        true => before,
        false => _glyphBefore(paragraph, content, line),
      };
      final (x, rightward) = _inlineX(
        paragraph,
        content,
        line,
        ended,
        after,
        readsRight,
      );
      run.outOfFlow.add(node);
      run.outOfFlowOffsets
        ..add(x)
        ..add(top);
      run.outOfFlowReadsRight.add(rightward);
    }
  }

  /// The edge the lines of [run] start from, inside the run.
  static double _startEdge(InlineRun run, bool readsRight) =>
      switch (readsRight) {
        true => run.glyphShift + run.width,
        false => run.glyphShift,
      };

  /// The offset in [text] a box noted after [length] code units stands at:
  /// past the [breaks] and the collapsible space written after it was met.
  static int _offset(
    String text,
    int length,
    int breaks, {
    required bool hasSpace,
  }) {
    var at = math.min(length, text.length);
    var left = breaks;
    final limit = math.min(text.length, at + breaks * 2 + _search);
    while (left > 0 && at < limit) {
      if (text.codeUnitAt(at) == 0x0A) left--;
      at++;
    }
    if (hasSpace && at < text.length && text.codeUnitAt(at) == 0x20) at++;
    return at;
  }

  /// The offset in [text] before the spaces that end at [at].
  static int _beforeSpaces(String text, int at) {
    var offset = at;
    while (offset > 0 && text.codeUnitAt(offset - 1) == 0x20) {
      offset--;
    }
    return offset;
  }

  /// Whether the [breaks] waiting before a box at [at] were left out of
  /// [text], as breaks that end it are.
  static bool _unwritten(String text, int at, int breaks) {
    if (breaks == 0 || at < text.length) return false;
    var written = 0;
    for (var offset = at - 1; offset >= 0 && offset >= at - _search; offset--) {
      final unit = text.codeUnitAt(offset);
      if (unit == 0x0A) {
        written++;
        continue;
      }
      if (unit != 0x200B) break;
    }
    return written < breaks;
  }

  static int _lineOf(LaidParagraph paragraph, int at, int lineCount) {
    if (lineCount <= 0) return -1;
    final line = math.min(
      paragraph.getLineNumberAt(at) ??
          paragraph.getLineNumberAt(math.max(0, at - 1)) ??
          lineCount - 1,
      lineCount - 1,
    );
    // A box met where a line wraps stays at the end of the line before,
    // after the spaces the wrap leaves there.
    final wrapsBefore =
        at > 0 &&
        at <= paragraph.text.length &&
        paragraph.text.codeUnitAt(at - 1) != 0x0A &&
        paragraph.getLineNumberAt(at - 1) == line - 1;
    return switch (wrapsBefore) {
      true => line - 1,
      false => line,
    };
  }

  /// The box of the glyph that ends before [at] on [line], or `null`.
  static ui.TextBox? _glyphBefore(LaidParagraph paragraph, int at, int line) {
    for (var offset = at - 1; offset >= 0 && offset >= at - _search; offset--) {
      if (paragraph.getLineNumberAt(offset) != line) return null;
      if (paragraph.text.codeUnitAt(offset) == 0x0A) return null;
      final boxes = paragraph.getBoxesForRange(offset, offset + 1);
      if (boxes.isNotEmpty) return boxes.first;
    }
    return null;
  }

  /// The box of the glyph that starts at or after [at] on [line], or `null`.
  static ui.TextBox? _glyphAfter(LaidParagraph paragraph, int at, int line) {
    final text = paragraph.text;
    final limit = math.min(text.length, at + _search);
    for (var offset = at; offset < limit; offset++) {
      if (paragraph.getLineNumberAt(offset) != line) return null;
      if (text.codeUnitAt(offset) == 0x0A) return null;
      final boxes = paragraph.getBoxesForRange(offset, offset + 1);
      if (boxes.isNotEmpty) return boxes.first;
    }
    return null;
  }

  /// Where an inline-level box between [before] and [after] stands, and
  /// whether it reads from the right there, which puts its right edge at
  /// that point. It reads as the text on both sides when they read alike,
  /// else as the paragraph, and sits against the text that reads as it
  /// does; beside a stretch read the other way, it stands past that whole
  /// stretch.
  static (double, bool) _inlineX(
    LaidParagraph paragraph,
    int at,
    int line,
    ui.TextBox? before,
    ui.TextBox? after,
    bool readsRight,
  ) {
    final base = switch (readsRight) {
      true => ui.TextDirection.rtl,
      false => ui.TextDirection.ltr,
    };
    final reads = switch ((before, after)) {
      (final left?, final right?) when left.direction == right.direction =>
        left.direction,
      _ => base,
    };
    final leftToRight = reads == ui.TextDirection.ltr;
    return (
      _pointX(paragraph, at, line, before, after, reads, leftToRight),
      !leftToRight,
    );
  }

  static double _pointX(
    LaidParagraph paragraph,
    int at,
    int line,
    ui.TextBox? before,
    ui.TextBox? after,
    ui.TextDirection reads,
    bool leftToRight,
  ) {
    if (before != null && before.direction == reads) {
      return switch (leftToRight) {
        true => before.right,
        false => before.left,
      };
    }
    if (after != null && after.direction == reads) {
      return switch (leftToRight) {
        true => after.left,
        false => after.right,
      };
    }
    if (before != null) {
      final (left, right) = _stretch(paragraph, at, line, before.direction, -1);
      return switch (leftToRight) {
        true => right,
        false => left,
      };
    }
    if (after != null) {
      final (left, right) = _stretch(paragraph, at, line, after.direction, 1);
      return switch (leftToRight) {
        true => left,
        false => right,
      };
    }
    final metrics = paragraph.getLineMetricsAt(line);
    if (metrics == null) return 0;
    return switch (leftToRight) {
      true => metrics.left,
      false => metrics.left + metrics.width,
    };
  }

  /// The left and right of the glyphs reading [direction] next to [at] on
  /// [line], before it for a [step] of -1 and after it for 1.
  static (double, double) _stretch(
    LaidParagraph paragraph,
    int at,
    int line,
    ui.TextDirection direction,
    int step,
  ) {
    final text = paragraph.text;
    var left = double.infinity;
    var right = double.negativeInfinity;
    var offset = switch (step < 0) {
      true => at - 1,
      false => at,
    };
    while (offset >= 0 && offset < text.length) {
      if (paragraph.getLineNumberAt(offset) != line) break;
      if (text.codeUnitAt(offset) == 0x0A) break;
      final boxes = paragraph.getBoxesForRange(offset, offset + 1);
      if (boxes.isNotEmpty) {
        final box = boxes.first;
        if (box.direction != direction) break;
        left = math.min(left, box.left);
        right = math.max(right, box.right);
      }
      offset += step;
    }
    if (left > right) return (0, 0);
    return (left, right);
  }
}
