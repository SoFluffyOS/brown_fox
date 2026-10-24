import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

import 'package:fluffy_render/src/layout/inline_builder.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

/// Lays out a stretch of inline-level nodes as lines of text inside one
/// paragraph, placing atomic inline boxes where the paragraph leaves room.
final class InlineLayouter {
  InlineLayouter(this.engine);

  final LayoutEngine engine;

  /// Builds and lays out the paragraph for [items] inside the block [block],
  /// [width] wide, or returns `null` when nothing in it takes space.
  InlineRun? layoutRun(
    int block,
    List<int> items,
    double width, {
    double indent = 0,
  }) {
    engine.runsLaidOut++;
    final run = InlineRun(
      id: engine.store.nextRunId(),
      items: items,
      block: block,
    );
    var builder = InlineBuilder(
      engine,
      blockNode: block,
      width: width,
      mode: AtomicMode.layout,
      indent: indent,
      items: items,
    )..addAll(items);
    if (!builder.hasContent && !builder.hasPendingBreaks) return null;
    var paragraph = builder.finish();
    var layoutWidth = _layoutWidth(paragraph, width, builder.blockNoWrap);
    if (layoutWidth > width + 0.5 && _mayBreakWords(block)) {
      // A word is wider than the line: lay it out again with break points.
      paragraph.dispose();
      builder = InlineBuilder(
        engine,
        blockNode: block,
        width: width,
        mode: AtomicMode.layout,
        indent: indent,
        breakLongWords: true,
        items: items,
      )..addAll(items);
      paragraph = builder.finish();
      layoutWidth = _layoutWidth(paragraph, width, builder.blockNoWrap);
    }
    run.width = width;
    run.layoutWidth = layoutWidth;
    run.height = paragraph.height;
    final lines = paragraph.computeLineMetrics();
    run.baseline = switch (lines.isEmpty) {
      true => paragraph.alphabeticBaseline,
      false => lines.first.baseline,
    };
    run.spans.addAll(builder.spans);
    run.boxes.addAll(builder.boxes);
    _recordPlaceholders(run, builder, paragraph);
    engine.paragraphs.put(run.id, paragraph);
    return run;
  }

  bool _mayBreakWords(int block) {
    final style = engine.style(block);
    return style.keywordOf(Prop.overflowWrap) != Kw.normal ||
        style.keywordOf(Prop.wordBreak) == Kw.breakWord;
  }

  /// Lays [paragraph] out at [width], or at the widest unbreakable word if
  /// that is wider, so words overflow instead of breaking mid-word.
  double _layoutWidth(ui.Paragraph paragraph, double width, bool noWrap) {
    paragraph.layout(ui.ParagraphConstraints(width: width));
    final widest = switch (noWrap) {
      true => paragraph.maxIntrinsicWidth.ceilToDouble(),
      false => paragraph.minIntrinsicWidth.ceilToDouble(),
    };
    if (widest <= width) return width;
    paragraph.layout(ui.ParagraphConstraints(width: widest));
    return widest;
  }

  void _recordPlaceholders(
    InlineRun run,
    InlineBuilder builder,
    ui.Paragraph paragraph,
  ) {
    final boxes = paragraph.getBoxesForPlaceholders();
    for (var index = 0; index < builder.placeholders.length; index++) {
      final node = builder.placeholders[index];
      if (index >= boxes.length) continue;
      if (node <= -2) {
        run.brokenImages.add(-2 - node);
        run.brokenOffsets
          ..add(boxes[index].left)
          ..add(boxes[index].top);
        continue;
      }
      if (node < 0) continue;
      run.atomics.add(node);
      final box = boxes[index];
      run.atomicOffsets
        ..add(box.left)
        ..add(box.top);
    }
  }

  /// Positions the atomic boxes of [run] relative to the run's block, once
  /// the run's own position is known.
  void placeRun(InlineRun run) {
    final offsets = run.atomicOffsets;
    final store = engine.store;
    for (var index = 0; index < run.atomics.length; index++) {
      final node = run.atomics[index];
      final left = offsets[index * 2] + store.marginLeft[node];
      final top = offsets[index * 2 + 1] + store.marginTop[node];
      engine.setPosition(node, run.x + left, run.y + top);
    }
  }

  /// The live paragraph of [run], rebuilt if the pool evicted it.
  ui.Paragraph paragraphFor(InlineRun run) {
    final live = engine.paragraphs[run.id];
    if (live != null) return live;
    final builder = InlineBuilder(
      engine,
      blockNode: run.block,
      width: run.width,
      mode: AtomicMode.reuse,
      items: run.items,
    )..addAll(run.items);
    final paragraph = builder.finish();
    paragraph.layout(ui.ParagraphConstraints(width: run.layoutWidth));
    engine.paragraphs.put(run.id, paragraph);
    return paragraph;
  }

  /// Forgets what is cached for [run].
  void forget(InlineRun run) {
    engine.paragraphs.remove(run.id);
    engine.pictures.remove(run.id);
  }
}
