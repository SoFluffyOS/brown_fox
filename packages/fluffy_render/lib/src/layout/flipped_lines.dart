import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

/// The lines of a `vertical-lr` flow, which is drawn mirrored across its
/// diagonal: each line is drawn flipped within its own band, so what it
/// holds keeps the side its glyphs face while the lines stack from the left
/// (see `WritingModes`). Painting, hit testing and script geometry flip
/// what is on a line, in the frame of its block, with these.
final class FlippedLines {
  FlippedLines(this._engine);

  final LayoutEngine _engine;

  /// The top and bottom, in [run]'s block, of the line [y] falls on there.
  (double, double) bandAt(InlineRun run, double y) {
    final paragraph = _engine.inline.paragraphFor(run);
    if (paragraph is! LaidParagraph || paragraph.lines.count == 0) {
      return (run.y, run.y + run.height);
    }
    final lines = paragraph.lines;
    final line = lines.lineAt(y - run.y);
    final top = run.y + lines.topOf(line);
    return (top, top + lines.heightOf(line));
  }

  /// The bands of every line of [run], in its block.
  List<(double, double)> bandsOf(InlineRun run) {
    final paragraph = _engine.inline.paragraphFor(run);
    if (paragraph is! LaidParagraph || paragraph.lines.count == 0) {
      return [(run.y, run.y + run.height)];
    }
    final lines = paragraph.lines;
    return [
      for (var line = 0; line < lines.count; line++)
        (run.y + lines.topOf(line), run.y + lines.topOf(line + 1)),
    ];
  }

  /// [y] flipped within the band of [run]'s line it falls on.
  double flipY(InlineRun run, double y) {
    final (top, bottom) = bandAt(run, y);
    return top + bottom - y;
  }

  /// [rect], in [run]'s block, flipped within the band of the line its
  /// middle falls on.
  ui.Rect flipRect(InlineRun run, ui.Rect rect) {
    final (top, bottom) = bandAt(run, rect.center.dy);
    return ui.Rect.fromLTRB(
      rect.left,
      top + bottom - rect.bottom,
      rect.right,
      top + bottom - rect.top,
    );
  }

  /// The run of [block] that holds the inline block [atomic], or `null`.
  InlineRun? runHolding(int block, int atomic) {
    final runs = _engine.store.runs[block];
    if (runs == null) return null;
    for (final run in runs) {
      if (run.atomics.contains(atomic)) return run;
    }
    return null;
  }

  /// The band of the line the inline block [atomic] of [run] stands on.
  (double, double) bandOfAtomic(InlineRun run, int atomic) =>
      bandAt(run, _engine.y(atomic) + _engine.height(atomic) / 2);

  /// [rect], in the frame of [parent], moved as the inline block [node] it
  /// lies in is when its line is drawn flipped: for a box on a line of a
  /// block whose lines flip, and unchanged otherwise.
  ui.Rect placeOnFlippedLine(int node, int parent, ui.Rect rect) {
    if (parent == DocumentArena.noNode) return rect;
    final writing = _engine.writing;
    if (!writing.isOnLine(node) || !writing.flipsLines(parent)) return rect;
    final run = runHolding(parent, node);
    if (run == null) return rect;
    final (top, bottom) = bandOfAtomic(run, node);
    return ui.Rect.fromLTRB(
      rect.left,
      top + bottom - rect.bottom,
      rect.right,
      top + bottom - rect.top,
    );
  }
}
