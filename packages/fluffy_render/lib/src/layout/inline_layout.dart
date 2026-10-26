import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

import 'package:fluffy_render/src/layout/inline_builder.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/native_lines.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/script_cache.dart';

/// Lays out a stretch of inline-level nodes as lines of text inside one
/// paragraph, placing atomic inline boxes where the paragraph leaves room.
final class InlineLayouter {
  InlineLayouter(this.engine);

  final LayoutEngine engine;

  /// Builds and lays out the paragraph for [items] inside the block [block],
  /// [width] wide, or returns `null` when nothing in it takes space. A
  /// [previous] run of the same items may let the new one start from one of
  /// its lines far above the part of the page being laid out.
  InlineRun? layoutRun(
    int block,
    List<int> items,
    double width, {
    double indent = 0,
    InlineRun? previous,
  }) {
    engine.runsLaidOut++;
    final run = InlineRun(
      id: engine.store.nextRunId(),
      items: items,
      block: block,
    )..indent = indent;
    final found = _headOf(previous, items, indent);
    var slack = previous?.headSlack ?? 0;
    var head = switch (found) {
      (:final count, :final atomics, :final height) => (
        count: count,
        atomics: atomics,
        height: height - slack,
      ),
      null => null,
    };
    // Measuring a stretch of plain text shaped its paragraph already.
    final measured = switch (indent > 0 || head != null) {
      true => null,
      false => engine.measured.take(engine.pass, block, items),
    };
    var spans = measured?.spans;
    var boxes = measured?.boxes;
    var placeholders = const <int>[];
    var tail = const <int>[];
    var tailPlaceholder = -1;
    var plain = false;
    var noWrap = measured?.noWrap ?? false;
    var script = measured?.script;
    InlineBuilder build({required bool breakLongWords}) {
      final builder = _build(
        block,
        items,
        width,
        indent,
        breakLongWords: breakLongWords,
        head: head,
      );
      spans = builder.spans;
      boxes = builder.boxes;
      placeholders = builder.placeholders;
      tail = builder.tailNodes;
      tailPlaceholder = builder.tailPlaceholder;
      plain = builder.plainAtomics;
      noWrap = builder.blockNoWrap;
      return builder;
    }

    if (script != null) _markLaidOut(items);
    if (script == null) {
      final builder = build(breakLongWords: false);
      if (!builder.hasContent && !builder.hasPendingBreaks) return null;
      script = builder.finish();
    }
    var shaped = _shape(script, measured?.paragraph, width, noWrap);
    // The head's line is its placeholder and the text's leading: once that
    // is known, the placeholder is sized so the line is the one it replaces.
    if ((found, head, shaped.paragraph) case (
      (count: _, atomics: _, :final height),
      final placed?,
      final built?,
    )) {
      final line = built.getLineMetricsAt(0)?.height ?? placed.height;
      final off = line - height;
      if (off.abs() > 0.01) {
        built.dispose();
        slack += off;
        head = (
          count: placed.count,
          atomics: placed.atomics,
          height: height - slack,
        );
        script = build(breakLongWords: false).finish();
        shaped = _shape(script, null, width, noWrap);
      }
    }
    if (shaped.layoutWidth > width + 0.5 && _mayBreakWords(block)) {
      // A word is wider than the line: lay it out again with break points.
      shaped.paragraph?.dispose();
      script = build(breakLongWords: true).finish();
      shaped = _shape(script, null, width, noWrap);
      run.breaksLongWords = true;
    }
    run.width = width;
    run.plainLines = shaped.plainLines;
    run.layoutWidth = shaped.layoutWidth;
    run.height = shaped.height;
    run.baseline = shaped.baseline;
    run.spans.addAll(spans ?? const []);
    run.boxes.addAll(boxes ?? const []);
    run.tailNodes.addAll(tail);
    run.plainAtomics = plain;
    run.headSlack = slack;
    if (head case (:final count, :final atomics, :final height)) {
      run
        ..headItems = count
        ..headHeight = height;
      final kept = previous?.atomics ?? const <int>[];
      final keptOffsets = previous?.atomicOffsets ?? const <double>[];
      for (var index = 0; index < atomics; index++) {
        final node = kept[index];
        run.atomics.add(node);
        run.atomicOffsets
          ..add(keptOffsets[index * 2])
          ..add(keptOffsets[index * 2 + 1]);
        engine.deferral.reused(node);
      }
    }
    final paragraph = shaped.paragraph;
    if (paragraph != null) {
      _recordPlaceholders(run, placeholders, paragraph, tailPlaceholder);
      if (placeholders.length >= _linesKeptFrom && plain) {
        var top = 0.0;
        run.lineTops = [
          for (final line in paragraph.computeLineMetrics())
            (top, top += line.height).$1,
        ];
      }
      engine.paragraphs.put(run.id, paragraph);
    }
    return run;
  }

  /// Clears the layout flags of [items] and the inline boxes inside them, as
  /// the builder does as it walks them, for a run that takes the script
  /// measuring built: a flag left raised would stop a later change below it
  /// from reaching the block.
  void _markLaidOut(List<int> items) {
    final arena = engine.arena;
    for (final item in items) {
      if (!arena.isElement(item)) {
        arena.dirtyFlags[item] &= ~DirtyFlags.layout;
        continue;
      }
      final style = engine.style(item);
      if (style.isDisplayNone || style.isOutOfFlow || style.isFloat) continue;
      arena.dirtyFlags[item] &= ~DirtyFlags.layout;
      _markLaidOut(engine.flowChildren(item));
    }
  }

  /// Runs of at least this many atomic boxes keep their line tops.
  static const int _linesKeptFrom = 64;

  /// Where a new run of [items] may start from [previous]: the number of
  /// leading items left out, how many of its atomic boxes they hold, and
  /// the top of the line the rest starts on. Only for a run of nothing but
  /// atomic boxes and spaces, unchanged since, whose line starts three
  /// screens above the part of the page being laid out, so a pass that
  /// extends a paragraph of thousands of inline blocks does not build all
  /// of it again.
  ({int count, int atomics, double height})? _headOf(
    InlineRun? previous,
    List<int> items,
    double indent,
  ) {
    if (previous == null || indent > 0 || !previous.plainAtomics) return null;
    if (previous.breaksLongWords) return null;
    final deferral = engine.deferral;
    if (!deferral.limit.isFinite || deferral.holdsForTarget) return null;
    final cut = deferral.limit - 3 * engine.viewportHeight - deferral.flowY;
    final lines = previous.lineTops;
    var line = -1;
    for (var index = lines.length - 1; index > 0; index--) {
      if (lines[index] <= cut) {
        line = index;
        break;
      }
    }
    if (line < 0) return null;
    final top = lines[line];
    final atomics = previous.atomics;
    final offsets = previous.atomicOffsets;
    var first = -1;
    for (var index = 0; index < atomics.length; index++) {
      if (offsets[index * 2 + 1] >= top - 0.5) {
        first = index;
        break;
      }
    }
    if (first <= 0) return null;
    final count = items.indexOf(atomics[first]);
    if (count <= 0) return null;
    final arena = engine.arena;
    for (var index = 0; index < count; index++) {
      final item = items[index];
      // A text node is never laid out on its own, so only text script set
      // tells it changed.
      final changed = switch (arena.isElement(item)) {
        true =>
          arena.dirtyFlags[item] & DirtyFlags.layout != 0 ||
              deferral.isDeferred(item),
        false => arena.textOverrides.containsKey(item),
      };
      if (changed || previous.items[index] != item) return null;
    }
    return (count: count, atomics: first, height: top);
  }

  /// Lays out the paragraph of [script] at [width], from the numbers an equal
  /// script gave before when there are some. The paragraph is `null` then: it
  /// is built when something needs to draw it. A [measured] paragraph is
  /// used as it is.
  ({
    ui.Paragraph? paragraph,
    double layoutWidth,
    double height,
    double baseline,
    int plainLines,
  })
  _shape(
    ParagraphScript script,
    ui.Paragraph? measured,
    double width,
    bool noWrap,
  ) {
    if (measured == null && script.isRepeatable) {
      final known = engine.scripts.run(script, width);
      if (known != null) {
        return (
          paragraph: null,
          layoutWidth: known.layoutWidth,
          height: known.height,
          baseline: known.baseline,
          plainLines: 0,
        );
      }
    }
    if (measured == null && !noWrap) {
      // Plain text breaks into lines in Dart; its paragraph is built when
      // something draws it.
      if (engine.plainLines.layout(script, width) case final plain?) {
        return (
          paragraph: null,
          layoutWidth: width,
          height: plain.height,
          baseline: plain.baseline,
          plainLines: plain.lines,
        );
      }
    }
    if (measured == null) engine.shapedParagraphs++;
    final paragraph = measured ?? script.build();
    final layoutWidth = _layoutWidth(paragraph, width, noWrap);
    // The first line only; asking for every line allocates one object each.
    final first = paragraph.getLineMetricsAt(0);
    final baseline = NativeLines.baseline(paragraph, first);
    final height = NativeLines.height(paragraph, script, first);
    if (script.isRepeatable) {
      // One line that fits stays one line, as tall, at any wider width.
      final fits = layoutWidth == width && paragraph.numberOfLines == 1;
      engine.scripts.storeRun(
        script,
        width,
        RunMetrics(layoutWidth, height, baseline),
        fitsFrom: switch (fits) {
          true => paragraph.maxIntrinsicWidth.ceilToDouble(),
          false => null,
        },
      );
    }
    return (
      paragraph: paragraph,
      layoutWidth: layoutWidth,
      height: height,
      baseline: baseline,
      plainLines: 0,
    );
  }

  InlineBuilder _build(
    int block,
    List<int> items,
    double width,
    double indent, {
    required bool breakLongWords,
    ({int count, int atomics, double height})? head,
  }) {
    final rest = switch (head) {
      (:final count, atomics: _, height: _) => items.sublist(count),
      null => items,
    };
    final builder = InlineBuilder(
      engine,
      blockNode: block,
      width: width,
      mode: AtomicMode.layout,
      indent: indent,
      breakLongWords: breakLongWords,
      items: rest,
    );
    if (head != null) builder.addHead(head.height);
    return builder..addAll(rest);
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
    List<int> placeholders,
    ui.Paragraph paragraph,
    int tailPlaceholder,
  ) {
    if (placeholders.isEmpty) return;
    final boxes = paragraph.getBoxesForPlaceholders();
    for (var index = 0; index < placeholders.length; index++) {
      final node = placeholders[index];
      if (index >= boxes.length) continue;
      if (index == tailPlaceholder) run.tailTop = boxes[index].top;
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
    for (final node in run.tailNodes) {
      engine.setPosition(
        node,
        run.x + store.marginLeft[node],
        run.y + run.tailTop + store.marginTop[node],
      );
    }
  }

  /// The live paragraph of [run], rebuilt if the pool evicted it.
  ui.Paragraph paragraphFor(InlineRun run) {
    final live = engine.paragraphs[run.id];
    if (live != null) return live;
    final rest = run.items.sublist(run.headItems);
    final builder = InlineBuilder(
      engine,
      blockNode: run.block,
      width: run.width,
      mode: AtomicMode.reuse,
      indent: run.indent,
      breakLongWords: run.breaksLongWords,
      collapseFrom: switch (run.tailNodes.isEmpty) {
        true => DocumentArena.noNode,
        false => run.tailNodes.first,
      },
      items: rest,
    );
    if (run.headItems > 0) builder.addHead(run.headHeight);
    builder.addAll(rest);
    final script = builder.finish();
    final paragraph = script.build();
    paragraph.layout(ui.ParagraphConstraints(width: run.layoutWidth));
    engine.paragraphs.put(run.id, paragraph);
    if (run.plainLines > 0 && !_drawsAsLaidOut(run, script, paragraph)) {
      _correct(run, script);
    }
    return paragraph;
  }

  /// Whether [paragraph] holds the lines, height and first baseline worked
  /// out in Dart for [run].
  static bool _drawsAsLaidOut(
    InlineRun run,
    ParagraphScript script,
    ui.Paragraph paragraph,
  ) {
    if (paragraph.numberOfLines != run.plainLines) return false;
    final first = paragraph.getLineMetricsAt(0);
    final height = NativeLines.height(paragraph, script, first);
    final baseline = NativeLines.baseline(paragraph, first);
    return (height - run.height).abs() < 0.01 &&
        (baseline - run.baseline).abs() < 0.01;
  }

  /// The paragraph of [run] broke into other lines than worked out in Dart:
  /// its block is laid out again, and the script shaped natively from now.
  void _correct(InlineRun run, ParagraphScript script) {
    run.plainLines = 0;
    engine.plainLines.distrust(script);
    engine.arena.markDirty(run.block, DirtyFlags.layout);
    engine.onLayoutStale?.call();
  }

  /// Forgets what is cached for [run].
  void forget(InlineRun run) {
    engine.paragraphs.remove(run.id);
    engine.pictures.remove(run.id);
  }
}
