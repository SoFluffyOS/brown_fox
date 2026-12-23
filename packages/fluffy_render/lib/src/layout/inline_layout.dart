import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/baseline_shift.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/cloned_edges.dart';
import 'package:fluffy_render/src/layout/edge_line_ends.dart';
import 'package:fluffy_render/src/layout/edge_sides.dart';
import 'package:fluffy_render/src/layout/first_line_styles.dart';
import 'package:fluffy_render/src/layout/float_lines.dart';
import 'package:fluffy_render/src/layout/glued_lines.dart';
import 'package:fluffy_render/src/layout/indented_lines.dart';
import 'package:fluffy_render/src/layout/inline_builder.dart';
import 'package:fluffy_render/src/layout/intrinsic_sizes.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/last_line_align.dart';
import 'package:fluffy_render/src/layout/last_line_justify.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';
import 'package:fluffy_render/src/layout/long_word_lines.dart';
import 'package:fluffy_render/src/layout/mixed_line_ends.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/pretty_lines.dart';
import 'package:fluffy_render/src/layout/punctuation_trim.dart';
import 'package:fluffy_render/src/layout/script_cache.dart';
import 'package:fluffy_render/src/layout/soft_hyphens.dart';
import 'package:fluffy_render/src/layout/static_points.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/text_shadows.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// Lays out a stretch of inline-level nodes as lines of text inside one
/// paragraph, placing atomic inline boxes where the paragraph leaves room.
final class InlineLayouter {
  InlineLayouter(this.engine);

  final LayoutEngine engine;

  /// Builds and lays out the paragraph for [items] inside the block [block],
  /// [width] wide, or returns `null` when nothing in it takes space. A
  /// [previous] run of the same items may let the new one start from one of
  /// its lines far above the part of the page being laid out. With room
  /// [beside] floats, each line stands in the room left at its height.
  /// With [scoreBalance] off, `text-wrap: balance` text keeps the lines
  /// the text engine breaks, for trials at narrower widths.
  InlineRun? layoutRun(
    int block,
    List<int> items,
    double width, {
    double indent = 0,
    double breakIndent = 0,
    BoxExtent? marker,
    InlineRun? previous,
    FloatRoom? beside,
    int clampLines = 0,
    bool scoreBalance = true,
  }) {
    // Boxes laid out inside the run lay out runs of their own.
    final outer = _scoresBalance;
    _scoresBalance = scoreBalance;
    final run = _layoutRun(
      block,
      items,
      width,
      indent: indent,
      breakIndent: breakIndent,
      marker: marker,
      previous: previous,
      beside: beside,
      clampLines: clampLines,
    );
    _scoresBalance = outer;
    return run;
  }

  /// Whether the run being shaped breaks `text-wrap: balance` text as
  /// Chrome scores its lines.
  bool _scoresBalance = true;

  InlineRun? _layoutRun(
    int block,
    List<int> items,
    double width, {
    required double indent,
    required double breakIndent,
    required BoxExtent? marker,
    required InlineRun? previous,
    required FloatRoom? beside,
    required int clampLines,
  }) {
    engine.runsLaidOut++;
    final run =
        InlineRun(id: engine.store.nextRunId(), items: items, block: block)
          ..indent = indent
          ..breakIndent = breakIndent
          ..marker = marker
          ..clampLines = clampLines;
    final indented = indent != 0 || breakIndent != 0 || marker != null;
    final found = switch (indented) {
      true => null,
      false => _headOf(previous, items),
    };
    var slack = previous?.headSlack ?? 0;
    var head = switch (found) {
      (:final count, :final atomics, :final height) => (
        count: count,
        atomics: atomics,
        height: height - slack,
      ),
      null => null,
    };
    final firstLineStyle = FirstLineStyles.of(engine, block, items);
    FirstLine? firstLine;
    // Lines broken as `text-wrap: pretty` or `balance` asks may end at the
    // places marked for floats.
    final marksWraps =
        beside != null ||
        switch (engine.style(block).keywordOf(Prop.textWrapStyle)) {
          Kw.pretty || Kw.balance => true,
          _ => false,
        };
    // Measuring a stretch of plain text shaped its paragraph already.
    final measured = switch (indented ||
        head != null ||
        marksWraps ||
        firstLineStyle != null ||
        clampLines > 0) {
      true => null,
      false => engine.measured.take(engine.pass, block, items),
    };
    var spans = measured?.spans;
    var boxes = measured?.boxes;
    var edges = measured?.edges;
    var placeholders = const <int>[];
    var tail = const <int>[];
    var tailPlaceholder = -1;
    var plain = false;
    var noWrap = measured?.noWrap ?? false;
    var script = measured?.script;
    var isolated = const <int>{};
    var cloneBreaks = const <int>{};
    var cloned = const <int>{};
    var clonedRooms = const <int>[];
    var clampEnd = -1;
    var atomicAt = const <int, int>{};
    InlineBuilder build() {
      final builder = _build(
        block,
        items,
        width,
        indent,
        breakIndent,
        marker: marker,
        head: head,
        isolated: isolated,
        cloneBreaks: cloneBreaks,
        marksWraps: marksWraps,
        firstLine: firstLine,
        clampLines: clampLines,
        clampEnd: clampEnd,
      );
      spans = builder.spans;
      boxes = builder.boxes;
      edges = builder.edges;
      atomicAt = builder.atomicAt;
      placeholders = builder.placeholders;
      tail = builder.tailNodes;
      tailPlaceholder = builder.tailPlaceholder;
      plain = builder.plainAtomics;
      cloned = builder.cloned.nodes;
      clonedRooms = builder.cloned.written;
      if (beside != null) {
        final starts = builder.itemStarts;
        beside.anchorOffsets = [
          for (final (_, item) in beside.anchored)
            switch (item < starts.length) {
              true => starts[item],
              false => builder.length,
            },
        ];
      }
      noWrap = builder.blockNoWrap;
      return builder;
    }

    if (script != null) _markLaidOut(items);
    if (script == null) {
      final builder = build();
      if (!builder.hasContent && !builder.hasPendingBreaks) return null;
      script = builder.finish();
    }
    // Where boxes land is kept with the numbers for a paragraph that says
    // the same again, unless the run stands for lines left out or broken
    // pictures.
    bool boxesKept() =>
        head == null &&
        tailPlaceholder < 0 &&
        !placeholders.any((node) => node <= -2);
    final settled = switch (script.hasTabs && !noWrap && beside == null) {
      true => _settleTabs(script, width),
      false => null,
    };
    var shaped = _shape(
      script,
      settled ?? measured?.paragraph,
      width,
      noWrap,
      boxesKept: boxesKept(),
      beside: beside,
    );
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
        script = build().finish();
        shaped = _shape(
          script,
          null,
          width,
          noWrap,
          boxesKept: false,
          beside: beside,
        );
      }
    }
    // The text engine fills a clamped last line with what fits before its
    // ellipsis; Chrome ends it where it breaks unclamped.
    if (clampLines > 0) {
      if (_clampEnd(script, shaped.paragraph, clampLines) case final end?) {
        shaped.paragraph?.dispose();
        clampEnd = end;
        script = build().finish();
        shaped = _shape(
          script,
          null,
          width,
          noWrap,
          boxesKept: false,
          beside: beside,
        );
      }
    }
    // The first line is written in its `::first-line` styles: laid out in
    // them throughout first, which finds where it ends, then written in
    // them up to there.
    if (firstLineStyle != null) {
      ParagraphScript writeFirstLine(int end, {bool breaks = false}) {
        shaped.paragraph?.dispose();
        firstLine = (end: end, restyle: firstLineStyle, breaks: breaks);
        final written = build().finish();
        shaped = _shape(
          written,
          null,
          width,
          noWrap,
          boxesKept: false,
          beside: beside,
          needsLines: true,
        );
        return written;
      }

      script = writeFirstLine(_wholeParagraph);
      if (_firstLineEnd(shaped.paragraph) case final end?) {
        script = writeFirstLine(end);
        // Text after the end, in the block's smaller styles, moved up.
        if (_firstLineEnd(shaped.paragraph) != end) {
          script = writeFirstLine(end, breaks: true);
        }
      }
    }
    // A box whose edges were written for the text around it and that is
    // split over lines is written again with its edges where it reads.
    var edged = script;
    for (var pass = 0; pass < _edgePasses; pass++) {
      final split = switch (shaped.paragraph) {
        final built? => EdgeSides.split(edged, built),
        null => const <int>{},
      };
      if (split.isEmpty) break;
      shaped.paragraph?.dispose();
      isolated = {...isolated, ...split};
      edged = build().finish();
      shaped = _shape(
        edged,
        null,
        width,
        noWrap,
        boxesKept: false,
        beside: beside,
      );
    }
    // Lines that start inside a cloned box are written again with its
    // edges around them, until they start where the edges stand.
    for (var pass = 0; pass < _clonePasses && edged.holdsClonedBoxes; pass++) {
      final built = shaped.paragraph;
      if (built == null) break;
      final starts = ClonedEdges.lineStarts(
        built,
        boxes ?? const [],
        cloned,
        clonedRooms,
      );
      final settled =
          starts.length == cloneBreaks.length &&
          starts.containsAll(cloneBreaks);
      if (settled) break;
      built.dispose();
      cloneBreaks = starts;
      edged = build().finish();
      shaped = _shape(
        edged,
        null,
        width,
        noWrap,
        boxesKept: false,
        beside: beside,
      );
    }
    script = edged;
    run.cloneBreaks = cloneBreaks;
    run.clonedBoxes = switch (cloneBreaks.isEmpty) {
      true => const {},
      false => cloned,
    };
    run.isolatedEdges = isolated;
    run.alignedApart = script.alignedApart;
    run.floatPlan = script.floatPlan;
    run.wrapMarks = marksWraps;
    run.scoreBalanced = script.scoreBalanced;
    run.width = width;
    run.keepsAbove = shaped.keepsAbove;
    run.keepsBelow = shaped.keepsBelow;
    run.blockStyle = engine.style(block);
    run.epoch = engine.store.epoch;
    run.fontVersion = engine.text.fonts.version;
    run.glyphShift = switch (engine.writing.inUse &&
        engine.writing.laysOutTurned(block)) {
      true => 0,
      false => script.glyphShift,
    };
    run.plainLines = shaped.plainLines;
    run.atomicAt = atomicAt;
    run.clampEnd = clampEnd;
    run.clampCut =
        clampEnd >= 0 || (shaped.paragraph?.didExceedMaxLines ?? false);
    run.clampedLines = switch (clampLines) {
      0 => 0,
      _ => shaped.paragraph?.numberOfLines ?? 0,
    };
    run.layoutWidth = shaped.layoutWidth;
    run.boxOverflow = shaped.boxOverflow;
    run.height = shaped.height;
    run.baseline = shaped.baseline;
    run.lastBaseline = shaped.lastBaseline;
    run.spans.addAll(spans ?? const []);
    run.boxes.addAll(boxes ?? const []);
    run.edges.addAll(edges ?? const []);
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
    if (shaped.boxes case final known?) {
      _placeAt(run, placeholders, known, tailPlaceholder);
      if (shaped.lineTops case final tops?) run.lineTops = tops;
    }
    final paragraph = shaped.paragraph;
    if (paragraph != null) {
      final landed = _recordPlaceholders(
        run,
        placeholders,
        paragraph,
        tailPlaceholder,
      );
      if (run.plainAtomics && paragraph.numberOfLines > 1) {
        _keepAtomicLines(run, paragraph);
      }

      // The boxes left in the head count too: a run that went on from one
      // kept no line tops, so the slice after it found no head and built
      // the paragraph from its first box again, every other slice.
      final boxCount = placeholders.length + (head?.atomics ?? 0);
      if (boxCount >= _linesKeptFrom && plain) {
        var top = 0.0;
        run.lineTops = [
          for (final line in paragraph.computeLineMetrics())
            (top, top += line.height).$1,
        ];
      }
      if (script.hasBoxes && landed != null && boxesKept() && beside == null) {
        engine.scripts.storeRun(
          script,
          width,
          RunMetrics(
            run.layoutWidth,
            run.height,
            run.baseline,
            lastBaseline: run.lastBaseline,
            boxOverflow: run.boxOverflow,
            boxes: landed,
            lineTops: run.lineTops,
          ),
        );
      }
      if (paragraph case final LaidParagraph laid) {
        _decorateFromAround(laid, block);
        laid.boxWidth = run.width;
      }
      engine.paragraphs.put(run.id, paragraph);
    }
    if (script.outOfFlowElements.isNotEmpty) {
      final laid = paragraph ?? paragraphFor(run);
      if (laid is LaidParagraph) {
        StaticPoints.record(run, laid, _blockLevel);
      }
    }
    return run;
  }

  /// Whether the out-of-flow box [node] was a block before it was taken
  /// out of flow, which puts it below the line it is met on.
  bool _blockLevel(int node) =>
      engine.style(node).numberOf(Prop.inlineOrigin) == 0;

  /// Runs kept as they were by [reuse] since the engine was made.
  int runsReused = 0;

  /// [previous], the run [block] had for the same [items], kept as it is
  /// for a layout [width] wide when nothing in it changed since and its
  /// lines break the same there: a padding change resizes every box on a
  /// page by a pixel without moving a line. Returns `null` when it must be
  /// laid out again.
  InlineRun? reuse(
    InlineRun previous,
    int block,
    List<int> items,
    double width,
    double indent,
    double breakIndent,
  ) {
    final style = engine.style(block);
    final previousStyle = previous.blockStyle;
    final unchanged =
        previousStyle != null &&
        previous.epoch == engine.store.epoch &&
        previous.fontVersion == engine.text.fonts.version &&
        previous.indent == indent &&
        previous.floatPlan == null &&
        previous.columnPlan == null &&
        previous.breakIndent == breakIndent &&
        previous.headItems == 0 &&
        previous.clampLines == 0 &&
        previous.tailNodes.isEmpty &&
        previous.brokenImages.isEmpty &&
        _sameItems(previous.items, items) &&
        previousStyle.sameTextLayout(style) &&
        !_endsInEllipsis(style);
    if (!unchanged) return null;
    final resized = previous.width != width;
    final keepsLines =
        !resized ||
        (previous.layoutWidth == previous.width &&
            width > previous.keepsAbove &&
            width < previous.keepsBelow &&
            _alignsAtStart(style));
    if (!keepsLines) return null;
    final atomics = previous.atomics;
    // Boxes that may be estimated in this pass are laid out by the builder.
    if (atomics.isNotEmpty && engine.deferral.limit.isFinite) return null;
    final boxes = switch (atomics.isEmpty) {
      true => null,
      false => atomics.toSet(),
    };
    for (final item in items) {
      if (!_untouched(item, boxes, resized: resized)) return null;
    }
    for (final node in atomics) {
      if (!_sameAtomic(node, width, block)) return null;
    }
    // A run resized keeps lines as wide as the width; one at its own width
    // keeps the width it was laid out at, wider for a word that overflows.
    if (resized) previous.layoutWidth = width;
    previous
      ..width = width
      ..blockStyle = style;
    runsReused++;
    return previous;
  }

  static bool _sameItems(List<int> before, List<int> now) {
    if (before.length != now.length) return false;
    for (var index = 0; index < now.length; index++) {
      if (before[index] != now[index]) return false;
    }
    return true;
  }

  /// Whether [style] cuts its line off with an ellipsis, which sits at the
  /// width.
  static bool _endsInEllipsis(ComputedStyle style) =>
      style.keywordOf(Prop.textOverflow) == Kw.ellipsis &&
      style.whiteSpace == Kw.nowrap &&
      style.clipsContent;

  /// Whether lines of [style] start at the left whatever the width, so
  /// nothing on them moves when only the width does.
  static bool _alignsAtStart(ComputedStyle style) {
    final align = style.textAlign;
    final last = LastLineAlign.sideOf(style);
    // A last line justified (`LastLineJustify`) stretches to the width.
    return (align == Kw.start || align == Kw.left) &&
        (last == null || last == Kw.left) &&
        style.keywordOf(Prop.textAlignLast) != Kw.justify;
  }

  /// Whether [node] and what it holds are as the run laid them out: no
  /// layout flag raised since, and with a new width, no inline box sized
  /// by a percentage of it or centred by its line height (which turns on
  /// the width). Atomic [boxes] answer for themselves.
  bool _untouched(int node, Set<int>? boxes, {required bool resized}) {
    final arena = engine.arena;
    if (arena.dirtyFlags[node] & DirtyFlags.layout != 0) return false;
    if (!arena.isElement(node)) return true;
    if (boxes != null && boxes.contains(node)) return true;
    if (resized && _readsWidth(engine.style(node))) return false;
    final hasPseudo = arena.pseudoNodes.isNotEmpty;
    if (hasPseudo) {
      final before = arena.pseudoOf(node, before: true);
      final keeps =
          before == DocumentArena.noNode ||
          _untouched(before, boxes, resized: resized);
      if (!keeps) return false;
    }
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (!_untouched(child, boxes, resized: resized)) return false;
      child = arena.flatNextSibling(child);
    }
    if (!hasPseudo) return true;
    final after = arena.pseudoOf(node, before: false);
    return after == DocumentArena.noNode ||
        _untouched(after, boxes, resized: resized);
  }

  static bool _readsWidth(ComputedStyle style) =>
      style.percentOf(Prop.paddingLeft) != 0 ||
      style.percentOf(Prop.paddingRight) != 0 ||
      style.percentOf(Prop.paddingTop) != 0 ||
      style.percentOf(Prop.paddingBottom) != 0 ||
      style.percentOf(Prop.marginLeft) != 0 ||
      style.percentOf(Prop.marginRight) != 0 ||
      style.percentOf(Prop.marginTop) != 0 ||
      style.percentOf(Prop.marginBottom) != 0 ||
      style.keywordOf(Prop.verticalAlign) == Kw.middle;

  /// Lays the atomic box [node] out [width] wide as the builder does, and
  /// tells whether it takes the room on its line it took before.
  bool _sameAtomic(int node, double width, int block) {
    final store = engine.store;
    final outerWidth =
        engine.width(node) + store.marginLeft[node] + store.marginRight[node];
    final outerHeight =
        engine.height(node) + store.marginTop[node] + store.marginBottom[node];
    final baseline = store.baseline[node];
    final left = store.marginLeft[node];
    final top = store.marginTop[node];
    engine.block.layout(
      node,
      width,
      shrinkToFit: true,
      bfcRoot: true,
      containingHeight: engine.block.atomicContainingHeight(
        block,
        engine.style(node),
      ),
    );
    final sameBaseline =
        (baseline.isNaN && store.baseline[node].isNaN) ||
        baseline == store.baseline[node];
    return sameBaseline &&
        left == store.marginLeft[node] &&
        top == store.marginTop[node] &&
        outerWidth ==
            engine.width(node) +
                store.marginLeft[node] +
                store.marginRight[node] &&
        outerHeight ==
            engine.height(node) +
                store.marginTop[node] +
                store.marginBottom[node];
  }

  /// Gives a run of nothing but atomic boxes on several lines the widths
  /// its lines hold for, from where the paragraph put its boxes: every line
  /// ends with its rightmost box, and no line's first box fits after the
  /// line above it even with no space between.
  void _keepAtomicLines(InlineRun run, ui.Paragraph paragraph) {
    final boxes = paragraph.getBoxesForPlaceholders();
    var lines = 1;
    var right = double.negativeInfinity;
    var previousLeft = double.negativeInfinity;
    var previousTop = double.negativeInfinity;
    var widest = 0.0;
    var narrowest = double.infinity;
    for (final box in boxes) {
      final startsLine = box.left < previousLeft && box.top > previousTop;
      if (startsLine) {
        lines++;
        final pulled = right + box.right - box.left;
        if (pulled < narrowest) narrowest = pulled;
        right = box.right;
      }
      if (box.right > right) right = box.right;
      if (box.right > widest) widest = box.right;
      previousLeft = box.left;
      previousTop = box.top;
    }
    // A line this could not tell from the one before leaves the breaks
    // unknown.
    if (lines != paragraph.numberOfLines) return;
    run
      ..keepsAbove = widest + _atomicTolerance
      ..keepsBelow = narrowest - _atomicTolerance;
  }

  /// How far from a line's extent a width must stay for the native breaker
  /// to be sure to break the same, as in the Dart breaker.
  static const double _atomicTolerance = 0.05;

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

  /// How many times a paragraph is built again for boxes split over lines
  /// whose edges it set for the text around them: a box set again may move
  /// the lines of another.
  static const int _edgePasses = 2;
  static const int _clonePasses = 4;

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
  ) {
    if (previous == null || !previous.plainAtomics) return null;
    final deferral = engine.deferral;
    if (!deferral.limit.isFinite || deferral.holdsForTarget) return null;
    var cut = deferral.limit - 3 * engine.viewportHeight - deferral.flowY;
    // A pass that goes on below the last one keeps every line that one laid
    // out: an idle slice of a page of 1,400 inline blocks built the three
    // screens above where it went on again, 200 boxes a slice.
    final before = deferral.laidOutTo;
    if (before < deferral.limit) cut = math.max(cut, before - deferral.flowY);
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
    LaidParagraph? paragraph,
    double layoutWidth,
    double boxOverflow,
    double height,
    double baseline,
    double lastBaseline,
    int plainLines,
    double keepsAbove,
    double keepsBelow,
    Float64List? boxes,
    List<double>? lineTops,
  })
  _shape(
    ParagraphScript script,
    ui.Paragraph? measured,
    double width,
    bool noWrap, {
    required bool boxesKept,
    FloatRoom? beside,
    bool needsLines = false,
  }) {
    // Lines beside floats are planned on native paragraphs, and their
    // numbers are not kept for the same script clear of floats.
    if (beside != null) {
      // A plan from an earlier pass would end the trial lines where it did.
      script
        ..floatPlan = null
        ..forcedBreaks = const [];
      final plan = FloatLines.plan(script, beside);
      script
        ..floatPlan = plan
        ..forcedBreaks = script.withRewrites(plan?.breaks ?? const []);
    }
    final free = beside == null;
    // Edges set for the text around them are checked against the lines of a
    // paragraph, which numbers kept or worked out in Dart do not have, and
    // where a first line ends is read from them.
    final checked =
        script.edgeSuspects.isNotEmpty ||
        script.holdsClonedBoxes ||
        script.clampLines > 0 ||
        PrettyLines.applies(script) ||
        LastLineJustify.applies(script) ||
        !free ||
        needsLines;
    final cached =
        !checked && (script.isRepeatable || (script.hasBoxes && boxesKept));
    if (measured == null && cached) {
      final known = engine.scripts.run(script, width);
      final complete = !script.hasBoxes || known?.boxes != null;
      if (known != null && complete) {
        return (
          boxes: known.boxes,
          lineTops: known.lineTops,
          paragraph: null,
          layoutWidth: known.layoutWidth,
          boxOverflow: known.boxOverflow,
          height: known.height,
          baseline: known.baseline,
          lastBaseline: known.lastBaseline,
          plainLines: known.plainLines,
          keepsAbove: known.keepsAbove,
          keepsBelow: known.keepsBelow,
        );
      }
    }
    if (measured == null && !noWrap && !checked) {
      // Plain text breaks into lines in Dart; its paragraph is built when
      // something draws it.
      if (engine.plainLines.layout(script, width) case final plain?) {
        if (script.isRepeatable) {
          engine.scripts.storeRun(
            script,
            width,
            RunMetrics(
              width,
              plain.height,
              plain.baseline,
              lastBaseline: plain.lastBaseline,
              keepsAbove: plain.keepsAbove,
              keepsBelow: plain.keepsBelow,
              plainLines: plain.lines,
            ),
          );
        }
        return (
          boxes: null,
          lineTops: null,
          paragraph: null,
          layoutWidth: width,
          boxOverflow: 0.0,
          height: plain.height,
          baseline: plain.baseline,
          lastBaseline: plain.lastBaseline,
          plainLines: plain.lines,
          keepsAbove: plain.keepsAbove,
          keepsBelow: plain.keepsBelow,
        );
      }
    }
    if (measured == null) engine.shapedParagraphs++;
    final (paragraph: broken, :layoutWidth, :boxOverflow) = _layOut(
      measured ?? script.build(),
      width,
      noWrap,
      script,
    );
    final hyphened = SoftHyphens.drawn(
      script,
      PunctuationTrim.trimmed(
        script,
        EdgeLineEnds.hung(
          script,
          MixedLineEnds.hung(
            script,
            GluedLines.kept(
              script,
              switch (layoutWidth == width) {
                true => PrettyLines.broken(
                  script,
                  broken,
                  width,
                  balance: _scoresBalance,
                ),
                false => broken,
              },
              layoutWidth,
            ),
            layoutWidth,
          ),
          layoutWidth,
        ),
        layoutWidth,
      ),
      layoutWidth,
    );
    // `text-align-last: justify` stretches the last lines to the width.
    final native = switch (layoutWidth == width) {
      true => LastLineJustify.stretched(script, hyphened, width),
      false => hyphened,
    };
    final paragraph = laid(script, native);
    final baseline = paragraph.alphabeticBaseline;
    final lastBaseline = paragraph.lines.lastBaseline;
    final height = paragraph.height;
    // One line that fits stays one line, as tall, at any wider width.
    final fits = layoutWidth == width && paragraph.numberOfLines == 1;
    final fitsFrom = switch (fits) {
      true => LayoutUnit.ceil(paragraph.maxIntrinsicWidth),
      false => null,
    };
    final keepsAbove = switch (fitsFrom) {
      null => double.infinity,
      final from => RunMetrics.justUnder(from),
    };
    final keepsBelow = switch (fitsFrom) {
      null => double.negativeInfinity,
      _ => double.infinity,
    };
    if (script.isRepeatable && free) {
      engine.scripts.storeRun(
        script,
        width,
        RunMetrics(
          layoutWidth,
          height,
          baseline,
          lastBaseline: lastBaseline,
          keepsAbove: keepsAbove,
          keepsBelow: keepsBelow,
        ),
        fitsFrom: fitsFrom,
      );
    }
    return (
      boxes: null,
      lineTops: null,
      paragraph: paragraph,
      layoutWidth: layoutWidth,
      boxOverflow: boxOverflow,
      height: height,
      baseline: baseline,
      lastBaseline: lastBaseline,
      plainLines: 0,
      keepsAbove: keepsAbove,
      keepsBelow: keepsBelow,
    );
  }

  /// A first line long enough to hold any paragraph.
  static const int _wholeParagraph = 1 << 30;

  /// Where the first line of [paragraph] ends in its text, or `null` when
  /// it is its only line, written in its first line's styles already.
  static int? _firstLineEnd(ui.Paragraph? paragraph) {
    if (paragraph == null || paragraph.numberOfLines < 2) return null;
    return paragraph.getLineBoundary(const ui.TextPosition(offset: 0)).end;
  }

  /// Where the last of [lines] lines of [script] ends when it breaks
  /// unclamped, as [clamped], cut to them, had text left over; `null` when it
  /// had none.
  static int? _clampEnd(
    ParagraphScript script,
    ui.Paragraph? clamped,
    int lines,
  ) {
    if (clamped == null || !clamped.didExceedMaxLines) return null;
    // Lines that read right to left are left to the text engine.
    if (script.blockStyle.keywordOf(Prop.direction) == Kw.rtl) return null;
    final natural = script.build(clamped: false)
      ..layout(ui.ParagraphConstraints(width: clamped.width));
    var end = 0;
    for (var line = 0; line < lines; line++) {
      end = natural.getLineBoundary(ui.TextPosition(offset: end)).end;
    }
    natural.dispose();
    return end;
  }

  InlineBuilder _build(
    int block,
    List<int> items,
    double width,
    double indent,
    double breakIndent, {
    BoxExtent? marker,
    ({int count, int atomics, double height})? head,
    Set<int> isolated = const {},
    Set<int> cloneBreaks = const {},
    bool marksWraps = false,
    FirstLine? firstLine,
    int clampLines = 0,
    int clampEnd = -1,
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
      breakIndent: breakIndent,
      marker: marker,
      isolatedEdges: isolated,
      cloneBreaks: cloneBreaks,
      wrapMarks: marksWraps,
      firstLine: firstLine,
      clampLines: clampLines,
      clampEnd: clampEnd,
      items: rest,
    );
    if (head != null) builder.addHead(head.height);
    return builder..addAll(rest);
  }

  /// Sets the tabs of [script] to reach their stops from where they stand
  /// when it wraps at [width], as a tab goes as far as the next stop from the
  /// start of its own line, and returns the paragraph that laid out so, or
  /// `null` when it is one line, which needs no tab set again, or the widths
  /// did not settle in a few passes.
  ui.Paragraph? _settleTabs(ParagraphScript script, double width) {
    for (var pass = 0; pass < _tabPasses; pass++) {
      final (:paragraph, layoutWidth: _, boxOverflow: _) = _layOut(
        script.build(),
        width,
        false,
        script,
      );
      if (paragraph.numberOfLines < 2) {
        paragraph.dispose();
        return null;
      }
      if (!script.settleTabs(paragraph)) return paragraph;
      paragraph.dispose();
    }
    return null;
  }

  /// How many times a paragraph is laid out to settle its tabs: a tab only
  /// depends on those before it on its line.
  static const int _tabPasses = 4;

  /// Lays [paragraph] out at [width]. A word wider than the line overflows
  /// it, as CSS has it, unless the style lets such a word break: the other
  /// words then wrap at the line, and the paragraph is laid out at the widest
  /// unbreakable word, which is read with the paragraph unwrapped, as a
  /// paragraph laid out narrower reports the pieces of a word it cut. A word
  /// that breaks moves to a line of its own first when it follows other words,
  /// as the text engine would fill the line with its first letters.
  ({ui.Paragraph paragraph, double layoutWidth, double boxOverflow}) _layOut(
    ui.Paragraph paragraph,
    double width,
    bool noWrap,
    ParagraphScript script,
  ) {
    final style = script.blockStyle;
    final forces = !noWrap && LongWordLines.handles(style);
    if (!noWrap && ParagraphScript.breaksLongWords(style)) {
      paragraph.layout(ui.ParagraphConstraints(width: width));
      if (!forces || paragraph.numberOfLines < 2) {
        return (paragraph: paragraph, layoutWidth: width, boxOverflow: 0.0);
      }
      final moved = LongWordLines.moved(script, paragraph, width);
      return _indentKept(script, moved, width, 0);
    }
    paragraph.layout(
      const ui.ParagraphConstraints(width: IntrinsicSizer.unbounded),
    );
    // A clamped paragraph is measured whole: cut to its lines, the text
    // engine counts the words it leaves out as one.
    final whole = switch (script.clampLines > 0) {
      true =>
        script.build(clamped: false)..layout(
          const ui.ParagraphConstraints(width: IntrinsicSizer.unbounded),
        ),
      false => paragraph,
    };
    final widest = switch ((noWrap, style.whiteSpace == Kw.breakSpaces)) {
      (true, _) => LayoutUnit.ceil(whole.maxIntrinsicWidth),
      (false, true) => LayoutUnit.ceil(
        IntrinsicSizer.widestPiece(whole, script.plainText),
      ),
      (false, false) => LayoutUnit.ceil(
        math.max(
          IntrinsicSizer.narrowestOf(whole, script.plainText),
          LongWordLines.widestGlued(script, whole),
        ),
      ),
    };
    if (!identical(whole, paragraph)) whole.dispose();
    final target = math.max(width, widest);
    // Boxes too wide for the line overflow it on lines of their own, which
    // the text engine gives them at the line's width: only a word too wide
    // needs the paragraph laid out wider, where it would cut the word.
    if (target > width &&
        !noWrap &&
        style.whiteSpace != Kw.breakSpaces &&
        _onlyBoxesOverflow(paragraph, script, width)) {
      paragraph.layout(ui.ParagraphConstraints(width: width));
      final startAligned =
          TextStyleBuilder.textAlign(style.textAlign) == ui.TextAlign.left;
      final longest = paragraph.longestLine;
      if (startAligned || longest <= width) {
        return _indentKept(
          script,
          paragraph,
          width,
          math.max(longest - width, 0.0),
        );
      }
    }
    if (forces && target > width) {
      final forced = LongWordLines.overflowing(script, width, target);
      if (forced != null) {
        paragraph.dispose();
        // The indent stays beside a first word wider than the line too.
        return _indentKept(script, forced, target, 0);
      }
    }
    paragraph.layout(ui.ParagraphConstraints(width: target));
    if (target == width) return _indentKept(script, paragraph, width, 0);
    return (paragraph: paragraph, layoutWidth: target, boxOverflow: 0.0);
  }

  /// [paragraph], laid out [width] wide with boxes reaching [boxOverflow]
  /// past it, or the paragraph that keeps its first piece beside the
  /// `text-indent` it starts with when its first line holds only the indent
  /// (see [IndentedLines]).
  ({ui.Paragraph paragraph, double layoutWidth, double boxOverflow})
  _indentKept(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
    double boxOverflow,
  ) {
    if (script.leadingIndent > 0) {
      final kept = IndentedLines.kept(script, paragraph, width);
      if (kept != null) {
        paragraph.dispose();
        return (
          paragraph: kept.paragraph,
          layoutWidth: kept.layoutWidth,
          boxOverflow: 0.0,
        );
      }
    }
    return (paragraph: paragraph, layoutWidth: width, boxOverflow: boxOverflow);
  }

  /// Whether every word of [script] fits [width], so what is wider than the
  /// line is boxes alone, as [paragraph], laid out on one line, sets it. A
  /// word glued to a box (see `GluedLines`) is measured with it, a word with
  /// the edges of inline boxes glued to it too.
  static bool _onlyBoxesOverflow(
    ui.Paragraph paragraph,
    ParagraphScript script,
    double width,
  ) {
    if (LongWordLines.widestGlued(script, paragraph) > width) return false;
    final text = script.plainText;
    final rooms = script.gluedRoomOffsets;
    var start = 0;
    for (var at = 0; at <= text.length; at++) {
      final ends =
          at == text.length ||
          switch (text.codeUnitAt(at)) {
            0x20 || 0x0A || 0x200B => true,
            0xFFFC => !rooms.contains(at),
            _ => false,
          };
      if (!ends) continue;
      if (at > start) {
        // The pieces' widths, summed: text read the other way may set them
        // apart on the line.
        var wide = 0.0;
        for (final box in paragraph.getBoxesForRange(start, at)) {
          wide += box.right - box.left;
        }
        if (wide > width) return false;
      }
      start = at + 1;
    }
    return true;
  }

  /// Places the boxes of [run] where [paragraph] put them, and returns
  /// the left and top of each placeholder, `null` when it has none or the
  /// paragraph dropped some.
  Float64List? _recordPlaceholders(
    InlineRun run,
    List<int> placeholders,
    ui.Paragraph paragraph,
    int tailPlaceholder,
  ) {
    if (placeholders.isEmpty) return null;
    final boxes = paragraph.getBoxesForPlaceholders();
    final landed = switch (boxes.length == placeholders.length) {
      true => Float64List(boxes.length * 2),
      false => null,
    };
    for (var index = 0; index < boxes.length && landed != null; index++) {
      landed[index * 2] = boxes[index].left;
      landed[index * 2 + 1] = boxes[index].top;
    }
    for (var index = 0; index < placeholders.length; index++) {
      final node = placeholders[index];
      if (index >= boxes.length) continue;
      if (index == tailPlaceholder) run.tailTop = boxes[index].top;
      if (node <= -2) {
        run.brokenImages.add(-2 - node);
        run.brokenOffsets
          ..add(boxes[index].left)
          ..add(boxes[index].top)
          ..add(boxes[index].right - boxes[index].left)
          ..add(boxes[index].bottom - boxes[index].top);
        continue;
      }
      if (node < 0) continue;
      run.atomics.add(node);
      final box = boxes[index];
      run.atomicOffsets
        ..add(box.left)
        ..add(box.top);
    }
    return landed;
  }

  /// Places the atomic boxes of [run] where a paragraph that said the same
  /// put them, from the left and top of each of its [placeholders].
  void _placeAt(
    InlineRun run,
    List<int> placeholders,
    Float64List landed,
    int tailPlaceholder,
  ) {
    for (var index = 0; index < placeholders.length; index++) {
      final node = placeholders[index];
      if (index == tailPlaceholder) run.tailTop = landed[index * 2 + 1];
      if (node < 0) continue;
      run.atomics.add(node);
      run.atomicOffsets
        ..add(landed[index * 2])
        ..add(landed[index * 2 + 1]);
    }
  }

  /// Positions the atomic boxes of [run] relative to the run's block, once
  /// the run's own position is known.
  void placeRun(InlineRun run) {
    final offsets = run.atomicOffsets;
    final store = engine.store;
    final drops = store.pictureDrops;
    for (var index = 0; index < run.atomics.length; index++) {
      final node = run.atomics[index];
      final left = offsets[index * 2] + store.marginLeft[node];
      var top = offsets[index * 2 + 1] + store.marginTop[node];
      // A generated picture stands below the top of the line it stands on.
      if (drops.isNotEmpty) top += drops[node] ?? 0;
      engine.setPosition(node, run.x + left, run.y + top);
    }
    // A picture shown as its `alt` is the box of the icon and the text.
    final broken = run.brokenOffsets;
    for (var index = 0; index < run.brokenImages.length; index++) {
      final node = run.brokenImages[index];
      final metrics = BoxMetrics(engine.style(node), run.width, engine.units);
      final before = metrics.borderLeft + metrics.paddingLeft;
      engine.setPosition(
        node,
        run.x + broken[index * 4] - before,
        run.y + broken[index * 4 + 1] + metrics.marginTop,
      );
      engine.setSize(
        node,
        broken[index * 4 + 2] +
            before +
            metrics.borderRight +
            metrics.paddingRight,
        broken[index * 4 + 3] - metrics.marginTop - metrics.marginBottom,
      );
    }
    final statics = run.outOfFlowOffsets;
    for (var index = 0; index < run.outOfFlow.length; index++) {
      final node = run.outOfFlow[index];
      store.staticX[node] = run.x + statics[index * 2];
      store.staticY[node] = run.y + statics[index * 2 + 1];
      store.staticLine[node] = run.block + 1;
      store.staticReadsRight[node] = switch (run.outOfFlowReadsRight[index]) {
        true => 1,
        false => 0,
      };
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
    // A paragraph kept from a pass at another width cuts its lines for
    // `text-overflow` at the width the run has now.
    if (live is LaidParagraph) live.boxWidth = run.width;
    if (live != null) return live;
    final (script, paragraph) = _built(run);
    engine.paragraphs.put(run.id, paragraph);
    if (run.plainLines > 0 && !_drawsAsLaidOut(run, script, paragraph)) {
      _correct(run, script);
    }
    return paragraph;
  }

  /// The paragraph of [run] drawn for the shadow [pass]: its lines as the
  /// text's, its text in the colors of its shadows. Not kept; the caller
  /// disposes it.
  ui.Paragraph shadowParagraphFor(InlineRun run, TextShadowPass pass) =>
      _built(run, pass: pass).$2;

  /// Paragraphs built from their runs since this layouter was made, for
  /// tests and profiling.
  int paragraphsBuilt = 0;

  (ParagraphScript, LaidParagraph) _built(
    InlineRun run, {
    TextShadowPass? pass,
  }) {
    paragraphsBuilt++;
    final rest = run.items.sublist(run.headItems);
    final builder = InlineBuilder(
      engine,
      blockNode: run.block,
      width: run.width,
      mode: AtomicMode.reuse,
      indent: run.indent,
      breakIndent: run.breakIndent,
      marker: run.marker,
      collapseFrom: switch (run.tailNodes.isEmpty) {
        true => DocumentArena.noNode,
        false => run.tailNodes.first,
      },
      isolatedEdges: run.isolatedEdges,
      alignedApart: run.alignedApart,
      cloneBreaks: run.cloneBreaks,
      wrapMarks: run.wrapMarks,
      clampLines: run.clampLines,
      clampEnd: run.clampEnd,
      items: rest,
    );
    if (run.headItems > 0) builder.addHead(run.headHeight);
    builder.addAll(rest);
    final script = builder.finish()
      ..shadowPass = pass
      ..columnPlan = run.columnPlan;
    if (run.ellipsisAfter) script.endsClamped = true;
    if (run.floatPlan case final plan?) {
      script
        ..floatPlan = plan
        ..forcedBreaks = plan.breaks;
    }
    final native = SoftHyphens.drawn(
      script,
      PunctuationTrim.trimmed(
        script,
        EdgeLineEnds.hung(
          script,
          MixedLineEnds.hung(
            script,
            GluedLines.kept(
              script,
              switch (run.layoutWidth == run.width) {
                true => PrettyLines.broken(
                  script,
                  _rebuilt(run, script, builder.blockNoWrap),
                  run.width,
                  balance: !run.balanced,
                ),
                false => _rebuilt(run, script, builder.blockNoWrap),
              },
              run.layoutWidth,
            ),
            run.layoutWidth,
          ),
          run.layoutWidth,
        ),
        run.layoutWidth,
      ),
      run.layoutWidth,
    );
    final paragraph = laid(script, native);
    _decorateFromAround(paragraph, run.block);
    return (script, paragraph);
  }

  /// Gives [paragraph], the text of [block], the decorations of the boxes
  /// around [block] that reach into it.
  void _decorateFromAround(LaidParagraph paragraph, int block) {
    final (outer, drops) = outerDecorationsOf(block);
    paragraph
      ..outerDecorations = outer
      ..outerDrops = drops;
  }

  /// The decorating boxes around [block] whose lines reach into its text,
  /// outermost first: a box's decorations reach the blocks in its flow, not
  /// floats, positioned boxes or boxes laid in a line.
  /// With them, how far below [block]'s baseline each draws its lines: as
  /// far as `vertical-align` raised the boxes between them.
  (List<ComputedStyle>, List<double>) outerDecorationsOf(int block) {
    final arena = engine.arena;
    List<ComputedStyle>? found;
    List<double>? drops;
    var drop = 0.0;
    var node = block;
    while (true) {
      final style = engine.style(node);
      final apart =
          style.isOutOfFlow ||
          style.isFloat ||
          switch (style.display) {
            Kw.inlineBlock ||
            Kw.inlineTable ||
            Kw.inlineFlex ||
            Kw.inlineGrid => true,
            _ => false,
          };
      if (apart) break;
      if (style.display == Kw.inline) {
        drop += BaselineShift.of(engine, node, style) ?? 0;
      }
      final parent = arena.flatParent(node);
      if (parent == DocumentArena.noNode || !arena.isElement(parent)) break;
      final outer = engine.style(parent);
      if (outer.decorationLine != 0 && outer.isVisible) {
        (found ??= []).insert(0, outer);
        (drops ??= []).insert(0, drop);
      }
      node = parent;
    }
    return (found ?? const [], drops ?? const []);
  }

  /// The native paragraph of [script] for [run], laid out as it was, with the
  /// lines forced around a word that does not fit.
  ui.Paragraph _rebuilt(InlineRun run, ParagraphScript script, bool noWrap) {
    final style = script.blockStyle;
    final forces = !noWrap && !run.balanced && LongWordLines.handles(style);
    final breaks = ParagraphScript.breaksLongWords(style);
    final overflows = run.layoutWidth > run.width + 0.5;
    if (forces && overflows && script.leadingIndent > 0) {
      if (_indentRebuilt(run, script, breaks) case final kept?) return kept;
    }
    if (forces && breaks) {
      final native = script.build()
        ..layout(ui.ParagraphConstraints(width: run.layoutWidth));
      if (native.numberOfLines < 2) return native;
      return LongWordLines.moved(script, native, run.layoutWidth);
    }
    if (forces && overflows) {
      final forced = LongWordLines.overflowing(
        script,
        run.width,
        run.layoutWidth,
      );
      if (forced != null) return forced;
    }
    return script.build()
      ..layout(ui.ParagraphConstraints(width: run.layoutWidth));
  }

  /// The paragraph of [script] for [run] with its first piece kept beside
  /// its `text-indent`, as [_layOut] laid it out, or `null` when that is not
  /// how the run was laid out.
  static ui.Paragraph? _indentRebuilt(
    InlineRun run,
    ParagraphScript script,
    bool breaksLongWords,
  ) {
    final before = script.forcedBreaks;
    var native = script.build()
      ..layout(ui.ParagraphConstraints(width: run.width));
    if (breaksLongWords && native.numberOfLines > 1) {
      native = LongWordLines.moved(script, native, run.width);
    }
    final kept = IndentedLines.kept(script, native, run.width);
    native.dispose();
    if (kept != null) {
      if ((kept.layoutWidth - run.layoutWidth).abs() < 0.01) {
        return kept.paragraph;
      }
      kept.paragraph.dispose();
    }
    script.forcedBreaks = before;
    return null;
  }

  /// Whether [paragraph] holds the lines, height and first baseline worked
  /// out in Dart for [run].
  static bool _drawsAsLaidOut(
    InlineRun run,
    ParagraphScript script,
    LaidParagraph paragraph,
  ) {
    if (paragraph.numberOfLines != run.plainLines) return false;
    return (paragraph.height - run.height).abs() < 0.01 &&
        (paragraph.alphabeticBaseline - run.baseline).abs() < 0.01;
  }

  /// [native], laid out already, with its lines standing where the inline
  /// boxes of [script] put them.
  static LaidParagraph laid(ParagraphScript script, ui.Paragraph native) =>
      LaidParagraph(
        native,
        (paragraph) => LineGeometry.measure(script, paragraph),
        script,
      );

  /// The paragraph of [run] broke into other lines than worked out in Dart:
  /// its block is laid out again, and the script shaped natively from now.
  void _correct(InlineRun run, ParagraphScript script) {
    run.plainLines = 0;
    engine.plainLines.distrust(script);
    engine.scripts.forget(script);
    engine.arena.markDirty(run.block, DirtyFlags.layout);
    engine.onLayoutStale?.call();
  }

  /// Forgets what is cached for [run].
  void forget(InlineRun run) {
    engine.paragraphs.remove(run.id);
    engine.pictures.remove(run.id);
    if (run.textShadowPasses case final passes?) {
      for (var index = 0; index < passes.length; index++) {
        engine.shadowPictures.remove(run.id * TextShadows.maxPasses + index);
      }
    }
    run.textShadowPasses = null;
  }
}
