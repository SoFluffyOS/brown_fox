import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/block_content_alignment.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/broken_alt.dart';
import 'package:fluffy_render/src/layout/control_metrics.dart';
import 'package:fluffy_render/src/layout/float_context.dart';
import 'package:fluffy_render/src/layout/float_lines.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/line_indents.dart';
import 'package:fluffy_render/src/layout/list_marker.dart';
import 'package:fluffy_render/src/layout/margin_escape.dart';
import 'package:fluffy_render/src/layout/multi_column.dart';
import 'package:fluffy_render/src/layout/quirk_margins.dart';
import 'package:fluffy_render/src/layout/replaced.dart';
import 'package:fluffy_render/src/layout/scroll_overflow.dart';
import 'package:fluffy_render/src/layout/split_edge_lines.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

typedef _FlowResult = ({
  double height,
  double topEscape,
  double topEscapeNegative,
  double bottomEscape,
  double bottomEscapeNegative,
  bool empty,
  double baseline,
  double lastBaseline,
});

/// Block formatting: sizes a box against its containing block, stacks its
/// block children with margin collapsing, and hands inline stretches to the
/// inline layouter. Flex and table containers delegate their contents.
final class BlockLayouter {
  BlockLayouter(this.engine) : _scroll = ScrollOverflow(engine);

  final LayoutEngine engine;

  /// The scrollable overflow of the box whose extents [_recordOverflow] is
  /// recording, which lays nothing out while it runs.
  final ScrollOverflow _scroll;

  /// How far a float's bottom edge may sit below a block's top and still be
  /// counted as touching it, for margins that settle after the estimate.
  static const double _floatReachSlack = 0.5;

  /// A box's own [margin] collapsed with the margin of a child that escaped
  /// through its edge, [escaped] in all with [escapedNegative] as its negative
  /// part: the largest positive one plus the most negative one, and that
  /// negative part.
  static (double, double) _collapsed(
    double margin,
    double escaped,
    double escapedNegative,
  ) {
    final positive = math.max(math.max(margin, 0.0), escaped - escapedNegative);
    final negative = math.min(math.min(margin, 0.0), escapedNegative);
    return (positive + negative, negative);
  }

  /// Lays out the box of [node] inside a containing block [containingWidth]
  /// wide. [forcedWidth] and [forcedHeight] are border-box sizes imposed by a
  /// flex or table parent. [shrinkToFit] sizes an auto width by content, for
  /// inline-blocks and floats. The box size lands in the arena's lanes, the
  /// collapsed margins, used horizontal margins and baseline in the store.
  /// The parent places the box. A [turnedStyle] lays the root of an
  /// orthogonal flow out in its turned frame (see [WritingModes]).
  void layout(
    int node,
    double containingWidth, {
    double? forcedWidth,
    double? forcedHeight,
    double? containingHeight,
    bool shrinkToFit = false,
    bool isRoot = false,
    bool bfcRoot = false,
    ComputedStyle? turnedStyle,
    // The room the insets of a positioned box take from its containing
    // block, which its content does not get.
    double insetWidth = 0,
    // A flex or grid item, whose container may answer this from the second
    // layout it keeps (see [LayoutMemo]).
    bool memo = false,
  }) {
    final arena = engine.arena;
    final store = engine.store;
    final style = turnedStyle ?? engine.style(node);
    final deferral = engine.deferral;
    final isCandidate = deferral.candidate;
    deferral.candidate = false;
    final turns =
        turnedStyle == null &&
        engine.writing.inUse &&
        !style.isDisplayNone &&
        engine.writing.isRoot(node);
    if (turns) {
      _layoutOrthogonal(
        node,
        style,
        containingWidth,
        forcedWidth: forcedWidth,
        forcedHeight: forcedHeight,
        containingHeight: containingHeight,
        shrinkToFit: shrinkToFit,
        isRoot: isRoot,
      );
      return;
    }
    if (style.isDisplayNone) {
      deferral.reused(node);
      engine.setSize(node, 0, 0);
      store.marginTop[node] = 0;
      store.marginBottom[node] = 0;
      store.marginTopNegative[node] = 0;
      store.marginBottomNegative[node] = 0;
      store.marginLeft[node] = 0;
      store.marginRight[node] = 0;
      return;
    }
    // With floats on the page, a block that shares its context with others
    // is laid out again every pass, since floats before it change its lines.
    final floatsOn = engine.styles.usesFloats;
    final display0 = style.display;
    final ownsContext = _ownsContext(node, style);
    final isBfc =
        floatsOn &&
        (isRoot ||
            ownsContext ||
            bfcRoot ||
            shrinkToFit ||
            forcedWidth != null ||
            style.isScrollContainer ||
            style.isOutOfFlow ||
            style.isFloat ||
            BlockContentAlignment.aligns(style) ||
            (display0 != Kw.block &&
                display0 != Kw.listItem &&
                display0 != Kw.inline));
    // Outside a float's reach a block lays out the same wherever it sits, so
    // it can be reused as long as it held no floats itself.
    final outer = engine.floats;
    if (outer != null && !outer.isEmpty) deferral.besideFloats(node);
    final reachesFloats =
        floatsOn &&
        !isBfc &&
        outer != null &&
        !outer.isEmpty &&
        outer.bottom > engine.floatY - _floatReachSlack;
    final floatsBefore = outer?.length ?? 0;
    final entryX = engine.floatX;
    final entryY = engine.floatY;
    // A block beside floats is kept when the floats it meets are the ones
    // it was laid out beside, where they stood then: each idle slice of
    // w3.org's specifications laid out again every paragraph beside the
    // figures floated before it.
    final reusable = switch ((floatsOn && !isBfc, outer)) {
      (true, final context?) when reachesFloats => _meetsSameFloats(
        node,
        context,
        floatsBefore,
        entryX,
        entryY,
      ),
      (true, _) =>
        engine.store.cacheFlags[node] & LayoutStore.cacheFloatFree != 0,
      (false, _) => true,
    };
    final memos = engine.memo;
    if (reusable &&
        engine.clampLeft == 0 &&
        !memos.isForced(node) &&
        _isCached(
          node,
          containingWidth,
          forcedWidth,
          forcedHeight,
          containingHeight,
          shrinkToFit,
        )) {
      if (store.heightFlags[node] & _percentBits != 0) engine.percentReads++;
      engine.blocksReused++;
      // The floats it holds are in its formatting context again, where the
      // boxes after it look for them.
      if (floatsOn && !isBfc && outer != null) {
        if (store.heldFloats[node] case final held?) {
          outer.addAll(held, dx: entryX, dy: entryY);
        }
      }
      switch (deferral.isPartial(node)) {
        case true:
          deferral.keptOwnView(node);
        case false:
          deferral.reused(node);
      }
      return;
    }
    final keeps =
        memo &&
        memos.isOpen &&
        bfcRoot &&
        !isRoot &&
        insetWidth == 0 &&
        engine.clampLeft == 0;
    final clamped = keeps && heightWithoutPercents.contains(node);
    if (keeps &&
        !memos.isForced(node) &&
        memos.recall(
          node,
          containingWidth,
          forcedWidth,
          forcedHeight,
          containingHeight,
          shrinkToFit,
          clamped,
        )) {
      if (store.heightFlags[node] & _percentBits != 0) engine.percentReads++;
      engine.blocksReused++;
      deferral.reused(node);
      return;
    }
    if (isCandidate &&
        engine.clampLeft == 0 &&
        deferral.tryDefer(node, style, containingWidth, forcedWidth)) {
      return;
    }
    if (engine.blocksSpent) {
      deferral.reused(node);
      engine.setSize(node, 0, 0);
      store.cacheFlags[node] &= ~LayoutStore.cacheValid;
      return;
    }
    memos.beforeLayout(node);
    final countAtEntry = deferral.enter(node);
    engine.blocksLaidOut++;
    if (store.fragments.isNotEmpty) store.fragments.remove(node);
    if (store.columnRules.isNotEmpty) store.columnRules.remove(node);
    if (store.tableColumns.isNotEmpty) store.tableColumns.remove(node);
    if (store.collapsedLines.isNotEmpty) store.collapsedLines.remove(node);
    if (store.legendBands.isNotEmpty) store.legendBands.remove(node);
    final percentBefore = engine.percentReads;
    final savedFloats = engine.floats;
    final savedFloatX = engine.floatX;
    final savedFloatY = engine.floatY;
    if (isBfc) {
      engine.floats = FloatContext();
      engine.floatX = 0;
      engine.floatY = 0;
    }
    final ownFloats = switch (isBfc) {
      true => engine.floats,
      false => null,
    };

    // A table row laid out here is the anonymous cell around what it holds
    // (its table places it): it takes no margin, border or padding, and its
    // height only stretches the row.
    final replaced = engine.measureReplaced(node, style);
    final rowCell = style.display == Kw.tableRow && replaced == null;
    final metrics = switch (rowCell) {
      true => BoxMetrics.none(),
      false => BoxMetrics(style, containingWidth, engine.units),
    };
    if (!rowCell) QuirkMargins.apply(engine, node, style, metrics);
    final isTableBox =
        style.display == Kw.table || style.display == Kw.inlineTable;
    final borderBox = style.sizesBorderBox;
    final extraWidth = metrics.extraWidth;
    final extraHeight = metrics.extraHeight;

    var definiteHeight = switch (rowCell && forcedHeight == null) {
      true => null,
      false => _definiteContentHeight(
        style,
        forcedHeight,
        containingHeight,
        replaced,
        extraHeight,
        borderBox,
      ),
    };
    store.contentHeight[node] = definiteHeight ?? double.nan;

    var borderBoxWidth = _borderBoxWidth(
      node,
      style,
      metrics,
      replaced,
      containingWidth,
      forcedWidth,
      shrinkToFit ||
          style.display == Kw.table ||
          style.display == Kw.inlineTable ||
          _fitsContent(node) ||
          _selfAlignment(node, style) != null,
      borderBox,
      definiteHeight,
      insetWidth,
    );
    // A width attribute is a width of its own that min-height and
    // max-height do not reach through the ratio.
    final widthGiven = replaced != null && _hintsSize(node, Atoms.width, style);
    if (replaced != null && forcedWidth == null && !widthGiven) {
      borderBoxWidth = _ratioClamped(
        style,
        replaced,
        borderBoxWidth,
        extraWidth - metrics.gutter,
        definiteHeight,
        containingHeight,
        extraHeight,
        borderBox,
      );
    }
    borderBoxWidth = _clampWidth(
      node,
      style,
      borderBoxWidth,
      containingWidth,
      extraWidth - metrics.gutter,
      metrics.marginWidth,
      borderBox,
      forcedWidth == null,
    );
    borderBoxWidth = math.max(borderBoxWidth, extraWidth);
    // A picture in a line that did not load and stands for nothing is an
    // empty inline box, whatever width it is given, as Chrome lays it out.
    if (replaced != null && engine.showsNothing(node, style)) {
      borderBoxWidth = extraWidth;
    }
    // A table is never narrower than its columns need, even where a flex or
    // grid container gives it its width.
    if (isTableBox) {
      // A table laid out turned, the root of an orthogonal flow, needs the
      // least room of its turned columns, not how wide it stands.
      final least = switch (turnedStyle) {
        null =>
          engine.table.fixedLeast(node) ??
              engine.intrinsic.contentMinContent(node),
        _ => engine.intrinsic.contentWidths(node).$1 + extraWidth,
      };
      borderBoxWidth = math.max(borderBoxWidth, least);
    }
    // A height a flex or grid container gives a table is its whole box's,
    // captions included, as Chrome sizes the table's wrapper: the table's
    // own box gets what they leave, its rows still holding it open.
    if (isTableBox && forcedHeight != null && definiteHeight != null) {
      final captions = engine.table.captionsHeight(node, borderBoxWidth);
      if (captions > 0) {
        definiteHeight = math.max(0.0, definiteHeight - captions);
        store.contentHeight[node] = definiteHeight;
      }
    }
    final contentWidth = borderBoxWidth - extraWidth;
    // The height an aspect-ratio gives a box of no height of its own, which
    // the percentages of its content resolve against, as in Chrome.
    final ratioHeight = switch ((
      replaced == null && definiteHeight == null,
      aspectRatio(style),
    )) {
      (true, final ratio?) => switch (ratioSizesBorderBox(style)) {
        true => math.max(0.0, borderBoxWidth / ratio - extraHeight),
        false => contentWidth / ratio,
      },
      _ => null,
    };
    // The boxes in its lines resolve their percentages against it too.
    if (ratioHeight != null) store.contentHeight[node] = ratioHeight;
    final frame = deferral.enterBox(
      node,
      style,
      replaced: replaced != null,
      contentHeight: definiteHeight,
    );
    _resolveHorizontalMargins(
      node,
      metrics,
      containingWidth,
      borderBoxWidth,
      forcedWidth != null || shrinkToFit,
    );
    // The parent set the floats' origin at the margin as written: auto
    // margins, and the slack a block that reads from the right gives its
    // left margin, move the block and where the floats meet its lines.
    if (!isBfc) engine.floatX += store.marginLeft[node] - metrics.marginLeft;

    final display = style.display;
    final isFlex = display == Kw.flex || display == Kw.inlineFlex;
    final isTable =
        (display == Kw.table || display == Kw.inlineTable) &&
        engine.table.holdsParts(node);
    final isGrid = display == Kw.grid || display == Kw.inlineGrid;
    final canCollapse =
        !isRoot &&
        !bfcRoot &&
        !ownsContext &&
        !shrinkToFit &&
        replaced == null &&
        !isFlex &&
        !isTable &&
        !style.isScrollContainer &&
        !style.isOutOfFlow &&
        !BlockContentAlignment.aligns(style) &&
        (display == Kw.block || display == Kw.listItem || display == Kw.inline);
    final heightIsAuto = definiteHeight == null;
    final minHeightSet =
        style.kindOf(Prop.minHeight) == ValueKind.length &&
        (style.pxOf(Prop.minHeight) != 0 ||
            style.percentOf(Prop.minHeight) != 0);
    final collapseTop =
        canCollapse && metrics.borderTop + metrics.paddingTop == 0;
    // A min-height lets the last child's bottom margin through as long as
    // it does not make the box taller than what it holds (see
    // bottomCollapses below).
    final collapseBottom =
        canCollapse &&
        heightIsAuto &&
        metrics.borderBottom + metrics.paddingBottom == 0;

    var contentHeight = 0.0;
    var topEscape = 0.0;
    var topEscapeNegative = 0.0;
    var bottomEscape = 0.0;
    var bottomEscapeNegative = 0.0;
    var empty = false;
    var baseline = double.nan;
    var lastBaseline = double.nan;
    // Only a block flow starts its runs from those it had.
    final flows = replaced == null && !isFlex && !isTable && !isGrid;
    _forgetRuns(node, keep: flows);
    if (replaced != null) {
      // A replaced box keeps its proportions when CSS changes only its
      // width, unless a height attribute gives it a height of its own, as a
      // presentational hint does in Chrome.
      final heightGiven = _hintsSize(node, Atoms.height, style);
      contentHeight = switch (replaced.ratio &&
          replaced.width > 0 &&
          !heightGiven) {
        true => contentWidth * replaced.height / replaced.width,
        false => replaced.height,
      };
      // An `aspect-ratio` of the border box gives it the height of its
      // border box.
      final styleRatio = aspectRatio(style);
      if (styleRatio != null && ratioSizesBorderBox(style) && !heightGiven) {
        contentHeight = math.max(
          0.0,
          borderBoxWidth / styleRatio - extraHeight,
        );
      }
      final arena = engine.arena;
      if (engine.replaced.heightAt(arena, node, contentWidth) case final at?) {
        contentHeight = at;
      }
      // With no ratio of its own, an aspect-ratio gives it the height its
      // width asks, as Chrome sizes an image with no source.
      final ownRatio =
          replaced.ratio && replaced.width > 0 && replaced.height > 0;
      if (!ownRatio) {
        if (aspectRatio(style) case final ratio?) {
          contentHeight = _ratioHeight(
            style,
            ratio,
            borderBoxWidth,
            contentWidth,
            extraHeight,
          );
        }
      }
      if (engine.replaced.baselineOf(arena, node) case final hostBaseline?) {
        baseline = hostBaseline;
      }
      if (engine.replaced.showsCentredText(engine.arena, node)) {
        baseline = _controlBaseline(node, style, contentHeight);
      }
      if (engine.isBrokenBlockPicture(node, style) &&
          !BrokenAlt.givesSize(
            engine.arena,
            engine.sizedBy(node),
            Atoms.height,
            style: style,
          )) {
        // An `aspect-ratio` gives it the height its width asks, whatever it
        // shows, as in Chrome.
        contentHeight = switch (aspectRatio(style)) {
          final ratio? => _ratioHeight(
            style,
            ratio,
            borderBoxWidth,
            contentWidth,
            extraHeight,
          ),
          null => BrokenAlt.heightAt(engine, node, style, contentWidth),
        };
      }
      final followsRatio =
          (replaced.ratio && replaced.width > 0 && !heightGiven) ||
          styleRatio != null;
      final specifiedWidth = switch (borderBox) {
        true => borderBoxWidth,
        false => contentWidth,
      };
      if (followsRatio && _holdsIconBox(node, style, specifiedWidth)) {
        contentHeight = math.max(contentHeight, BrokenAlt.iconBox);
      }
    }
    final columns = switch (replaced == null &&
        !isFlex &&
        !isTable &&
        !isGrid) {
      true => MultiColumn.of(style, contentWidth),
      false => null,
    };
    // The legend a fieldset shows in its top border, and the room it takes
    // there beyond the border, which comes out of the content box. One laid
    // out as flex or grid shows it there too, its items in the box below.
    var legend = DocumentArena.noNode;
    ({double room, double shift, double left, double right})? legendBand;
    final flowsLegend =
        arena.tagAtom[node] == Atoms.fieldset &&
        replaced == null &&
        !isFlex &&
        !isTable &&
        !isGrid &&
        columns == null &&
        turnedStyle == null;
    if (flowsLegend) legend = engine.renderedLegend(node);
    if (replaced == null && (isFlex || isGrid)) {
      legend = engine.borderLegend(node);
    }
    if (legend != DocumentArena.noNode) {
      legendBand = _placeLegend(legend, style, contentWidth, metrics);
    }
    final legendRoom = legendBand?.room ?? 0.0;
    // The height what a fieldset holds has below its legend.
    final itemsHeight = switch (definiteHeight ?? ratioHeight) {
      final height? when legendRoom > 0 => math.max(0.0, height - legendRoom),
      final height => height,
    };
    var flexReadsHeight = true;
    double? flexNatural;
    if (replaced == null && isFlex) {
      final (minimumHeight, maximumHeight) = switch (definiteHeight) {
        null => _heightRange(style, containingHeight, extraHeight, borderBox),
        _ => (null, null),
      };
      // A height given that percentages do not resolve against sizes the
      // flex container but gives its items no basis for theirs.
      final opened = memos.open();
      contentHeight = engine.flex.layout(
        node,
        contentWidth,
        itemsHeight,
        metrics,
        minHeight: switch (minimumHeight) {
          final least? => math.max(0.0, least - legendRoom),
          null => null,
        },
        maxHeight: switch (maximumHeight) {
          final most? => math.max(0.0, most - legendRoom),
          null => null,
        },
        heightIsClamped: heightWithoutPercents.contains(node),
      );
      memos.settle(opened);
      flexReadsHeight = engine.flex.readsOwnHeight;
      flexNatural = engine.flex.naturalHeight;
    }
    if (replaced == null && isGrid) {
      final opened = memos.open();
      contentHeight = engine.grid.layout(
        node,
        contentWidth,
        itemsHeight,
        metrics,
      );
      memos.settle(opened);
    }
    if (replaced == null && isTable) {
      contentHeight = engine.table.layout(
        node,
        contentWidth,
        definiteHeight,
        metrics,
      );
    }
    if (replaced == null && !isFlex && !isTable && !isGrid) {
      final flowHeight = itemsHeight;
      if (legendRoom > 0 && flowHeight != null) {
        store.contentHeight[node] = flowHeight;
      }
      final flow = _flow(
        node,
        columns?.width ?? contentWidth,
        metrics,
        collapseTop,
        collapseBottom,
        flowHeight,
        spanWidth: switch (columns) {
          null => null,
          _ => contentWidth,
        },
        legend: legend,
      );
      _forgetReplaced(node);
      contentHeight = flow.height;
      topEscape = flow.topEscape;
      topEscapeNegative = flow.topEscapeNegative;
      bottomEscape = flow.bottomEscape;
      bottomEscapeNegative = flow.bottomEscapeNegative;
      empty = flow.empty;
      baseline = flow.baseline;
      lastBaseline = flow.lastBaseline;
      // A marker outside with no line to stand on stands on a line of its
      // own at the top, which the item is at least as tall as, as in
      // Chrome; what the item holds keeps its place under it.
      final markerAlone =
          display == Kw.listItem && baseline.isNaN && _hasOutsideMarker(node);
      if (markerAlone) {
        final lines = engine.text.freshBoxes;
        var lineHeight = lines.lineHeight(style);
        baseline = lines.box(style).ascent;
        // With no block in the item, a marker taller than the text makes
        // its line taller.
        final ascent = switch (_holdsBlock(node)) {
          true => double.nan,
          false => _outsideMarkerAscent(node, style),
        };
        if (ascent > baseline) {
          lineHeight += ascent - baseline;
          baseline = ascent;
        }
        contentHeight = math.max(contentHeight, lineHeight);
      }
      if (columns != null) {
        final rows = <double>[];
        contentHeight = MultiColumn.balance(
          engine,
          node,
          metrics.contentTop,
          columns,
          flowHeight: contentHeight,
          fillHeight: switch (style.keywordOf(Prop.columnFill)) {
            Kw.auto => _columnFillHeight(style, definiteHeight, metrics),
            _ => null,
          },
          limitHeight: switch (_columnFillHeight(
            style,
            definiteHeight,
            metrics,
          )) {
            final limit when limit.isFinite => limit,
            _ => null,
          },
          rows: rows,
        );
        if (rows.isNotEmpty) {
          // The last row reaches down to the content box's bottom unless a
          // spanner stands under it.
          final lastBottom = rows[rows.length - 3] + rows[rows.length - 2];
          final lastEnds =
              lastBottom >= metrics.contentTop + contentHeight - 0.01;
          store.columnRules[node] = Float64List.fromList([
            metrics.contentLeft,
            columns.width,
            columns.gap,
            columns.count.toDouble(),
            switch (columns.rtl) {
              true => 1,
              false => 0,
            },
            switch (lastEnds) {
              true => 1,
              false => 0,
            },
            ...rows,
          ]);
        }
      }
    }
    if (replaced == null && (isFlex || isGrid)) {
      baseline = store.baseline[node];
    }
    if (isTable) {
      baseline = _firstRowBaseline(node) - metrics.contentTop;
      lastBaseline = baseline;
    }
    deferral.leaveBox(frame);
    if (isBfc) {
      engine.floats = savedFloats;
      engine.floatX = savedFloatX;
      engine.floatY = savedFloatY;
    }
    // A block that forms its own context contains its floats; with a height
    // of its own they still count as its content, which a table cell
    // aligns within that height. A box cut by a line clamp ends after its
    // last line, below them or not.
    if (ownFloats != null && !ownFloats.isEmpty && style.lineClamp == 0) {
      contentHeight = math.max(
        contentHeight,
        ownFloats.bottom - metrics.contentTop,
      );
    }
    // What the fieldset holds starts below its legend, which goes first
    // among what it paints.
    if (legendBand case (:final shift, :final left, :final right, room: _)) {
      if (legendRoom > 0) {
        engine.shiftContent(node, legendRoom);
        contentHeight += legendRoom;
        baseline += legendRoom;
        lastBaseline += legendRoom;
      }
      store.paintItems[node] = [legend, ...?store.paintItems[node]];
      store.legendBands[node] = (shift, left, right, legendRoom);
    }

    // A box that contains its size is as tall as if it held nothing, or
    // what `contain-intrinsic-height` gives, its content overflowing it.
    final sizeContained =
        replaced == null &&
        (engine.containsSize(style) ||
            style.keywordOf(Prop.containerType) == Kw.size);
    if (sizeContained) {
      contentHeight = LayoutEngine.intrinsicSizeOf(
        style,
        Prop.containIntrinsicHeight,
      );
    }
    // What the content takes, before an aspect-ratio sizes the box.
    final contentTaken = contentHeight;
    if (replaced == null && definiteHeight == null && !isTable) {
      // Content taller than the ratio stretches the box only through the
      // automatic minimum height, which a set min-height or a scroll
      // container does without; a box that only clips (`overflow: clip`)
      // keeps it, as in Chrome.
      final contentStretches =
          style.isAuto(Prop.minHeight) && !style.isScrollContainer;
      if (ratioHeight case final fromRatio?) {
        contentHeight = switch (contentStretches) {
          true => math.max(contentHeight, fromRatio),
          false => fromRatio,
        };
      }
    }
    // A flex container set to a height still records what its items take,
    // which its own automatic minimum as a column item reads.
    store.flowHeight[node] = switch ((flexNatural, definiteHeight)) {
      (final natural?, _?) => natural,
      _ => contentHeight,
    };
    var finalContentHeight = definiteHeight ?? contentHeight;
    // A table's height is the least it takes: its rows grow it, or the
    // anonymous one around content that is no table part.
    final tableGrows =
        definiteHeight != null &&
        replaced == null &&
        (display == Kw.table || display == Kw.inlineTable);
    if (tableGrows) {
      finalContentHeight = math.max(finalContentHeight, contentHeight);
    }
    // A cell stands as tall as its row makes it, whatever its min-height
    // and max-height say, as in Chrome.
    final rowSized = display == Kw.tableCell && forcedHeight != null;
    if (!rowCell && !rowSized) {
      finalContentHeight = _clampHeight(
        style,
        finalContentHeight,
        containingHeight,
        extraHeight,
        borderBox,
      );
    }
    // A min-height of min-content, max-content or fit-content is, in the
    // block axis, the height its content takes, which a set height then
    // does not cut: Starlight's sidebar, 100% tall, grows to its links.
    final contentMinimum = switch (style.keywordOf(Prop.minHeight)) {
      Kw.minContent || Kw.maxContent || Kw.fitContent => true,
      _ => false,
    };
    if (contentMinimum && replaced == null) {
      finalContentHeight = math.max(
        finalContentHeight,
        store.flowHeight[node],
      );
    }
    // A min-height that makes the box taller than what it holds takes the
    // place of the margin its last child would collapse through it, which
    // no longer escapes and is dropped, as Chrome lays it out; so does a
    // max-height that cuts what it holds.
    final bottomCollapses =
        collapseBottom &&
        !(minHeightSet && finalContentHeight > contentHeight + 0.001) &&
        finalContentHeight > contentHeight - 0.001;
    if (definiteHeight == null && _fillsView(node, style)) {
      // The margins its children's collapse through it count as its own.
      final margins =
          switch (collapseTop) {
            true => math.max(metrics.marginTop, topEscape),
            false => metrics.marginTop,
          } +
          switch (bottomCollapses) {
            true => math.max(metrics.marginBottom, bottomEscape),
            false => metrics.marginBottom,
          };
      finalContentHeight = math.max(
        finalContentHeight,
        _viewRoom(margins) - extraHeight,
      );
    }
    // A control showing a line of text centres it in the content box its
    // set height, min / max height or box sizing gives, taller or shorter
    // than the line, and stands on that text's baseline, as Chrome places a
    // 40px search field.
    if (replaced != null &&
        finalContentHeight != contentHeight &&
        engine.replaced.showsCentredText(arena, node)) {
      baseline = _controlBaseline(node, style, finalContentHeight);
    }
    // A checkbox or radio button stands on the bottom of its border box,
    // however tall a set height makes it.
    if (replaced != null &&
        engine.replaced.standsOnBorderBox(arena, node, style)) {
      baseline =
          finalContentHeight + metrics.paddingBottom + metrics.borderBottom;
    }
    // A color input stands on the bottom of its swatch.
    if (replaced != null && engine.replaced.isColorWell(arena, node)) {
      baseline = ControlMetrics.colorSwatchBottom(finalContentHeight);
    }
    if (replaced != null && _isBrokenSizedPicture(node, style)) {
      // The fallback of a sized picture stands on the bottom of its content:
      // the padding and border are below the baseline. One that shows its
      // `alt` text in a page of standards mode stands on that text's
      // baseline, as an inline block on its lines.
      final alt = BrokenAlt.textOf(engine, node);
      // The fallback is as tall as the height given, so under border-box
      // it reaches the padding and border past the content box, as Chrome
      // lays it out; a height attribute gives it as CSS does.
      final heightGiven =
          definiteHeight != null || _hintsSize(node, Atoms.height, style);
      final fallback = switch (borderBox && heightGiven) {
        true => finalContentHeight + extraHeight,
        false => finalContentHeight,
      };
      baseline = switch (alt.isEmpty || engine.styles.quirksMode) {
        true => fallback,
        false => BrokenAlt.linesAt(
          engine,
          alt,
          style,
          arena.styleId[node],
          contentWidth,
        ).$2,
      };
    }
    // A button with no line in it stands on the bottom of its content box,
    // so its padding and border are below the baseline, not on it.
    final holdsNoLine =
        arena.tagAtom[node] == Atoms.button &&
        replaced == null &&
        baseline.isNaN;
    if (holdsNoLine) {
      baseline = finalContentHeight;
      lastBaseline = finalContentHeight;
    } else if (arena.tagAtom[node] == Atoms.button &&
        replaced == null &&
        !isFlex &&
        !isGrid &&
        !isTable &&
        lastBaseline.isNaN) {
      // One whose content ends in a table, which gives it no last line,
      // stands on the bottom of that content, as Chrome places it.
      lastBaseline = contentTaken;
    }
    // A button centres its content vertically in the room a set height gives.
    final centresContent =
        arena.tagAtom[node] == Atoms.button &&
        replaced == null &&
        !isFlex &&
        !isGrid &&
        !isTable;
    if (centresContent && finalContentHeight > contentTaken) {
      final shift = (finalContentHeight - contentTaken) / 2;
      engine.shiftContent(node, shift);
      // Its text moves down with it, and the baselines with the text.
      if (!holdsNoLine) {
        baseline += shift;
        lastBaseline += shift;
      }
    }
    // A table cell taller than its content puts the content in its middle
    // or at its bottom, as its vertical-align asks; a block container, and
    // a cell, whose `align-content` asks puts it where that says.
    final alignsContent =
        flows && !centresContent && BlockContentAlignment.aligns(style);
    final cellRoom = switch ((flows && display == Kw.tableCell) ||
        alignsContent) {
      true => finalContentHeight - contentHeight,
      false => 0.0,
    };
    if (cellRoom > 0) {
      final drop = switch (alignsContent) {
        true => BlockContentAlignment.drop(style, cellRoom),
        false => switch (style.keywordOf(Prop.verticalAlign)) {
          Kw.middle => cellRoom / 2,
          Kw.bottom => cellRoom,
          _ => 0.0,
        },
      };
      if (drop > 0) {
        engine.shiftContent(node, drop);
        baseline += drop;
        lastBaseline += drop;
      }
    }
    var borderBoxHeight = finalContentHeight + extraHeight;
    // A table's captions stand above and below its border box, in its box.
    if (isTable) {
      if (store.captionRoom[node] case (final above, final below)) {
        engine.table.placeCaptionsBelow(node, above + borderBoxHeight);
        borderBoxHeight += above + below;
      }
    }

    final (effectiveTop, negativeTop) = switch (collapseTop) {
      true => _collapsed(metrics.marginTop, topEscape, topEscapeNegative),
      false => (metrics.marginTop, math.min(metrics.marginTop, 0.0)),
    };
    final (effectiveBottom, negativeBottom) = switch (bottomCollapses) {
      true => _collapsed(
        metrics.marginBottom,
        bottomEscape,
        bottomEscapeNegative,
      ),
      false => (metrics.marginBottom, math.min(metrics.marginBottom, 0.0)),
    };
    // An empty box of a set height of 0 lets its margins meet through it
    // as one of auto height does (CSS 2.1 8.3.1).
    final zeroHeight =
        canCollapse &&
        definiteHeight == 0 &&
        !minHeightSet &&
        metrics.borderBottom + metrics.paddingBottom == 0;
    final throughEmpty =
        collapseTop &&
        (bottomCollapses || zeroHeight) &&
        empty &&
        finalContentHeight == 0;

    engine.setSize(node, borderBoxWidth, borderBoxHeight);
    store.marginTop[node] = effectiveTop;
    store.marginBottom[node] = effectiveBottom;
    store.marginTopNegative[node] = negativeTop;
    store.marginBottomNegative[node] = negativeBottom;
    store.collapsesThrough[node] = switch (throughEmpty) {
      true => 1,
      false => 0,
    };
    store.baseline[node] = switch (baseline.isNaN) {
      true => double.nan,
      false => baseline + metrics.contentTop,
    };
    // Boxes laid out otherwise than in flow stand on their first line.
    store.lastBaseline[node] = switch ((lastBaseline.isNaN, baseline.isNaN)) {
      (false, _) => lastBaseline + metrics.contentTop,
      (true, false) when !flows => baseline + metrics.contentTop,
      _ => double.nan,
    };
    // A textarea stands on its first line in a baseline-aligned flex or
    // grid row, as Chrome aligns it; it has no last baseline, so on a line
    // of text it keeps standing on its bottom edge.
    if (replaced != null && arena.tagAtom[node] == Atoms.textarea) {
      store.baseline[node] =
          metrics.contentTop +
          engine.controls.textLine(ControlKind.field, style).baseline;
    }
    _applyRelativeOffset(node, style, containingWidth, containingHeight);
    // The overflow of a turned box is measured as the page sees it.
    _recordOverflow(node, switch (turnedStyle) {
      null => style,
      _ => engine.style(node),
    });
    // A block is kept with the floats it put in its context, which go into
    // the context again when it is: one no float before it reached lays
    // out the same wherever it sits, one beside floats where it meets the
    // same floats again. Laid out again every pass instead, the
    // table of contents of w3.org's specifications, whose section numbers
    // float, was most of each idle slice of their load.
    final heldFloats = (outer?.length ?? 0) - floatsBefore;
    final keepsFloats = floatsOn && !isBfc && heldFloats > 0;
    switch ((keepsFloats, outer)) {
      case (true, final context?):
        store.heldFloats[node] = context.copyFrom(
          floatsBefore,
          dx: -entryX,
          dy: -entryY,
        );
      case _:
        store.heldFloats.remove(node);
    }
    switch ((floatsOn && !isBfc && reachesFloats, outer)) {
      case (true, final context?):
        store.reachedFloats[node] = context.reachingFrom(
          entryY - _floatReachSlack,
          floatsBefore,
          dx: -entryX,
          dy: -entryY,
        );
      case _:
        store.reachedFloats.remove(node);
    }
    final floatFree = switch (floatsOn && !isBfc) {
      true => !reachesFloats,
      false => true,
    };
    final percentBelow = engine.percentReads != percentBefore;
    // A flex column that only holds its items grows without reflowing, but
    // shrinking it would shrink them.
    final growsOnly =
        isFlex &&
        !flexReadsHeight &&
        !isGrid &&
        !isTable &&
        replaced == null &&
        !centresContent &&
        !_sizesByHeight(style, Prop.minHeight) &&
        !_sizesByHeight(style, Prop.maxHeight) &&
        !percentBelow;
    final readsHeight =
        (isFlex && !growsOnly) ||
        isGrid ||
        isTable ||
        replaced != null ||
        centresContent ||
        _sizesByHeight(style, Prop.minHeight) ||
        _sizesByHeight(style, Prop.maxHeight) ||
        percentBelow;
    final percentHeight = _hasPercent(style);
    store.heightFlags[node] =
        switch (readsHeight) {
          true => LayoutStore.heightUnsafe,
          false => 0,
        } |
        switch (percentHeight) {
          true => LayoutStore.heightPercent,
          false => 0,
        } |
        switch (percentBelow) {
          true => LayoutStore.heightPercentBelow,
          false => 0,
        } |
        switch (growsOnly) {
          true => LayoutStore.heightGrowsOnly,
          false => 0,
        };
    if (percentHeight || percentBelow) engine.percentReads++;
    _remember(
      node,
      containingWidth,
      forcedWidth,
      forcedHeight,
      containingHeight,
      shrinkToFit,
      floatFree,
      widthFree:
          !isRoot &&
          _readsNoContainingWidth(
            node,
            style,
            replaced,
            forcedWidth: forcedWidth,
            shrinkToFit: shrinkToFit,
          ),
    );
    memos.afterLayout(node, kept: keeps, clamped: clamped);
    arena.dirtyFlags[node] &= ~DirtyFlags.layout;
    deferral.exit(node, countAtEntry);
  }

  static const int _percentBits =
      LayoutStore.heightPercent | LayoutStore.heightPercentBelow;

  /// Lays out the legend [legend] of a fieldset of [style], whose content
  /// box is [contentWidth] wide, as wide as its content, and places it in
  /// the fieldset's top border: centred in a border taller than it, else
  /// at the top, its top margin dropped, at the start of the content box
  /// or where its auto margins put it, as Chrome places it. Gives the room
  /// it takes beyond the border with its bottom margin, how far down the
  /// border is drawn through its middle, and its left and right edges.
  ({double room, double shift, double left, double right}) _placeLegend(
    int legend,
    ComputedStyle style,
    double contentWidth,
    BoxMetrics metrics,
  ) {
    final store = engine.store;
    final floatX = engine.floatX;
    final floatY = engine.floatY;
    final clampLeft = engine.clampLeft;
    engine.clampLeft = 0;
    layout(legend, contentWidth, shrinkToFit: true, bfcRoot: true);
    engine
      ..clampLeft = clampLeft
      ..floatX = floatX
      ..floatY = floatY;
    final legendStyle = engine.style(legend);
    final width = engine.width(legend);
    final height = engine.height(legend);
    final border = metrics.borderTop;
    final top = math.max(0.0, (border - height) / 2);
    final area = math.max(border, top + height + store.marginBottom[legend]);
    final start = metrics.contentLeft;
    final end = start + contentWidth;
    final x = switch ((
      legendStyle.isAuto(Prop.marginLeft),
      legendStyle.isAuto(Prop.marginRight),
      style.keywordOf(Prop.direction) == Kw.rtl,
    )) {
      (true, true, _) => start + (contentWidth - width) / 2,
      (true, false, _) ||
      (false, false, true) => end - width - store.marginRight[legend],
      _ => start + store.marginLeft[legend],
    };
    engine.setPosition(legend, x, top);
    return (
      room: area - border,
      shift: math.max(0.0, top + height / 2 - border / 2),
      left: x,
      right: x + width,
    );
  }

  /// Whether [style] asks for columns; such a box is laid out as its own
  /// formatting context.
  /// Ends the last line a line clamp kept, which showed all of its run's
  /// text, in an ellipsis, as Chrome puts one there when more follows it in
  /// the box the clamp cuts.
  void _endInEllipsis() {
    final run = engine.clampTail;
    if (run == null) return;
    engine.clampTail = null;
    run.ellipsisAfter = true;
    if (engine.paragraphs[run.id] case final LaidParagraph laid) {
      laid.script.endsClamped = true;
    }
  }

  /// The baseline of the control [node] that shows text, below its content
  /// top, in a content box [contentHeight] tall: a list box's first
  /// option's text, at the top of its first row; else its line of text
  /// centred in the box.
  double _controlBaseline(
    int node,
    ComputedStyle style,
    double contentHeight,
  ) {
    final arena = engine.arena;
    final listBox =
        arena.tagAtom[node] == Atoms.select &&
        engine.replaced.listBoxRows(arena, node) != null;
    if (listBox) return engine.controls.listBoxBaseline(style);
    final (lineHeight, lineBaseline) = engine.controlTextMetrics(node, style);
    return (contentHeight - lineHeight) / 2 + lineBaseline;
  }

  /// Whether the lines in [style]'s box count toward the line clamp of the
  /// flow it stands in: a box with a formatting context of its own keeps
  /// them to itself.
  static bool _flowsLines(ComputedStyle style) {
    final display = style.display;
    final flows = display == Kw.block || display == Kw.listItem;
    return flows && !style.isScrollContainer && !style.isFloat;
  }

  static bool _isMultiColumn(ComputedStyle style) =>
      !style.isAuto(Prop.columnCount) || !style.isAuto(Prop.columnWidth);

  /// Whether [node] holds a formatting context of its own whatever its
  /// display, as in Chrome: a fieldset, a button, a multi-column box and a
  /// box that contains its layout or paint.
  bool _ownsContext(int node, ComputedStyle style) {
    final tag = engine.arena.tagAtom[node];
    return tag == Atoms.fieldset ||
        tag == Atoms.button ||
        _isMultiColumn(style) ||
        engine.containsLayout(style);
  }

  bool _sizesByHeight(ComputedStyle style, int prop) {
    if (style.kindOf(prop) != ValueKind.length) return false;
    return style.pxOf(prop) != 0 || style.percentOf(prop) != 0;
  }

  bool _hasPercent(ComputedStyle style) =>
      style.kindOf(Prop.height) == ValueKind.length &&
      style.percentOf(Prop.height) != 0;

  /// Whether [node] was laid out beside the floats of [context] it meets
  /// now, at the same place against it.
  bool _meetsSameFloats(
    int node,
    FloatContext context,
    int floatsBefore,
    double entryX,
    double entryY,
  ) {
    final seen = engine.store.reachedFloats[node];
    if (seen == null) return false;
    final now = context.reachingFrom(
      entryY - _floatReachSlack,
      floatsBefore,
      dx: -entryX,
      dy: -entryY,
    );
    return FloatContext.sameReach(seen, now);
  }

  /// Gives [node] the border-box height [forcedHeight] without laying its
  /// content out again, when the last layout used the other inputs given and
  /// nothing inside reads the box's own height. Returns whether it did.
  bool resizeHeight(
    int node,
    double containingWidth, {
    double? forcedWidth,
    double? containingHeight,
    bool shrinkToFit = false,
    required double forcedHeight,
  }) {
    final store = engine.store;
    final heightFlags = store.heightFlags[node];
    if (heightFlags & LayoutStore.heightUnsafe != 0) return false;
    // Only taller than its own content, from a layout of that content.
    final shrinks =
        heightFlags & LayoutStore.heightGrowsOnly != 0 &&
        (!store.cacheForcedHeight[node].isNaN ||
            forcedHeight < engine.height(node));
    if (shrinks) return false;
    if (engine.arena.dirtyFlags[node] & DirtyFlags.layout != 0) return false;
    if (engine.deferral.isPartial(node)) return false;
    // A box whose own lanes are not the layout of what it holds is laid out.
    if (engine.memo.isDetached(node)) return false;
    final flags = store.cacheFlags[node];
    if (flags & LayoutStore.cacheValid == 0) return false;
    if ((flags & LayoutStore.cacheShrink != 0) != shrinkToFit) return false;
    final sameInputs =
        _same(store.cacheWidth[node], containingWidth) &&
        _same(store.cacheForcedWidth[node], forcedWidth) &&
        _same(store.cacheContainingHeight[node], containingHeight);
    if (!sameInputs) return false;
    engine.memo.beforeResize(node);
    final extra = BoxMetrics(
      engine.style(node),
      containingWidth,
      engine.units,
    ).extraHeight;
    engine.setSize(
      node,
      engine.width(node),
      math.max(forcedHeight, extra),
    );
    _recordOverflow(node, engine.style(node));
    store.cacheForcedHeight[node] = forcedHeight;
    if (store.heightFlags[node] & _percentBits != 0) engine.percentReads++;
    // What the box holds stays as laid out, which a pass that targets a
    // box inside it must know of to find that box exact.
    engine.blocksReused++;
    engine.deferral.reused(node);
    return true;
  }

  /// Gives an inline split around a block the box from the top left of
  /// the block that lays it out to the far corner of what it holds. Its
  /// children are placed by that block, so the inline stands at its origin
  /// and paints nothing of its own.
  void _sizeSplit(int inline, List<InlineRun> runs) {
    final arena = engine.arena;
    var right = 0.0;
    var bottom = 0.0;
    var child = arena.flatFirstChild(inline);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        right = math.max(right, engine.x(child) + engine.width(child));
        bottom = math.max(bottom, engine.y(child) + engine.height(child));
      }
      child = arena.flatNextSibling(child);
    }
    for (final run in runs) {
      final holds = run.items.any(
        (item) => arena.flatParent(item) == inline,
      );
      if (!holds) continue;
      right = math.max(right, run.x + run.layoutWidth);
      bottom = math.max(bottom, run.y + run.height);
    }
    engine.setPosition(inline, 0, 0);
    engine.setSize(inline, right, bottom);
    arena.dirtyFlags[inline] &= ~DirtyFlags.layout;
  }

  /// How far a run's lines may reach past its room and still fit it.
  static const double _overflowSlack = 0.5;

  /// Whether a `<br>` among [items] clears floats, which only lines planned
  /// one by one stand below.
  bool _clearsInside(List<int> items) {
    final arena = engine.arena;
    for (final item in items) {
      if (arena.tagAtom[item] != Atoms.br) continue;
      if (engine.style(item).clearSide != Kw.none) return true;
    }
    return false;
  }

  /// Whether the inline [node] ends in a forced break: a `<br>`, or an
  /// inline box whose last content is one.
  bool _endsInBreak(int node) {
    final arena = engine.arena;
    var at = node;
    while (true) {
      if (arena.tagAtom[at] == Atoms.br) return true;
      if (!arena.isElement(at)) return false;
      if (engine.classify(at) != FlowKind.inline) return false;
      if (engine.style(at).display != Kw.inline) return false;
      var child = arena.lastChildIdx[at];
      while (child != DocumentArena.noNode &&
          (engine.isCollapsibleBlank(child) ||
              (arena.isElement(child) &&
                  engine.classify(child) != FlowKind.inline))) {
        child = arena.prevSiblingIdx[child];
      }
      if (child == DocumentArena.noNode) return false;
      at = child;
    }
  }

  /// Places the floats that come after the text of [run]: on its last line
  /// while that line has room left for them, below the run after that, and
  /// below it when the run ends in a forced break ([afterBreak]), on the
  /// line the break starts.
  void _placeTrailing(
    InlineRun run,
    List<int> trailing,
    double originY,
    void Function(int child, {double? at}) placeFloat, {
    FloatRoom? beside,
    bool afterBreak = false,
  }) {
    final lines = engine.inline.paragraphFor(run).computeLineMetrics();
    final runTop = originY + run.y;
    var lineTop = runTop + run.height;
    var room = 0.0;
    if (lines.isNotEmpty && !afterBreak) {
      final last = lines.last;
      lineTop = runTop + last.baseline - last.ascent;
      // A last line beside floats has the room they leave it.
      final across = switch ((beside, run.floatPlan)) {
        (final known?, _?) => known.spanAt(
          lineTop - known.top,
          last.height,
        ),
        _ => null,
      };
      room = switch (across) {
        (final left, final right) => right - left - last.width,
        null => run.width - last.width,
      };
    }
    final below = runTop + run.height;
    // Floats that fit on a run of one line narrow it from their side, and
    // the line stands in the room left as its alignment puts it.
    var pushedLeft = 0.0;
    var pushedRight = 0.0;
    for (final child in trailing) {
      final style = engine.style(child);
      final box = BoxMetrics(style, run.width, engine.units);
      final specified = style.kindOf(Prop.width) == ValueKind.length;
      final borderBox = style.sizesBorderBox;
      final width = switch ((specified, borderBox)) {
        (true, true) => style.lengthOf(Prop.width, run.width),
        (true, false) => style.lengthOf(Prop.width, run.width) + box.extraWidth,
        // The max-content width is a border box already.
        _ => engine.intrinsic.maxContent(child),
      };
      final outer = width + box.marginWidth;
      final fits = outer <= room + 0.5;
      placeFloat(
        child,
        at: switch (fits) {
          true => lineTop,
          false => below,
        },
      );
      if (!fits) continue;
      room -= outer;
      switch (style.floatSide == Kw.left) {
        case true:
          pushedLeft += outer;
        case false:
          pushedRight += outer;
      }
    }
    if (lines.length != 1 || pushedLeft + pushedRight == 0) return;
    final blockStyle = engine.style(run.block);
    final readsRight = blockStyle.keywordOf(Prop.direction) == Kw.rtl;
    final shift = switch (blockStyle.keywordOf(Prop.textAlign)) {
      Kw.center => (pushedLeft - pushedRight) / 2,
      Kw.right => -pushedRight,
      Kw.left => pushedLeft,
      Kw.end when readsRight => pushedLeft,
      Kw.end => -pushedRight,
      _ when readsRight => -pushedRight,
      _ => pushedLeft,
    };
    if (shift == 0) return;
    run.x += shift;
    engine.inline.placeRun(run);
  }

  /// Lays out the root [node] of an orthogonal flow: its height, as set or
  /// as the room available (the containing block's height or else the
  /// viewport's), is the width its turned frame's lines fill, shrunk to fit
  /// its content; its width is how far those lines stack, unless set. The
  /// box takes its place in its parent with its sides as written.
  void _layoutOrthogonal(
    int node,
    ComputedStyle style,
    double containingWidth, {
    required double? forcedWidth,
    required double? forcedHeight,
    required double? containingHeight,
    required bool shrinkToFit,
    required bool isRoot,
  }) {
    final store = engine.store;
    final writing = engine.writing;
    final turned = writing.innerStyle(node);
    final metrics = BoxMetrics(style, containingWidth, engine.units);
    final turnedMetrics = BoxMetrics(turned, containingWidth, engine.units);
    final borderBox = style.sizesBorderBox;
    double? content(int prop, double? forced, double extra, double? basis) {
      if (forced != null) return math.max(0.0, forced - extra);
      if (style.kindOf(prop) != ValueKind.length) return null;
      if (style.percentOf(prop) != 0 && basis == null) return null;
      final value = style.lengthOf(prop, basis ?? 0);
      return math.max(0.0, switch (borderBox) {
        true => value - extra,
        false => value,
      });
    }

    final setHeight = content(
      Prop.height,
      forcedHeight,
      metrics.extraHeight,
      containingHeight,
    );
    final setWidth = switch (shrinkToFit && forcedWidth == null) {
      true => content(Prop.width, null, metrics.extraWidth, containingWidth),
      false => content(
        Prop.width,
        forcedWidth,
        metrics.extraWidth,
        containingWidth,
      ),
    };
    // Without a containing block size the viewport gives the room, along
    // the axis the lines run: its height for lines running down, its width
    // for lines running across inside a flow running down.
    final viewportRoom = switch (writing.laysOutTurned(node)) {
      true => engine.viewportHeight,
      false => engine.viewportWidth,
    };
    final room = math.max(
      0.0,
      (containingHeight ?? viewportRoom) -
          metrics.extraHeight -
          metrics.marginHeight,
    );
    // The root element fills the viewport along its lines, as any block
    // fills its containing block; other roots shrink to fit.
    final inline =
        setHeight ??
        switch (isRoot) {
          true => room,
          false => () {
            final (least, most) = engine.intrinsic.contentWidths(node);
            return math.min(math.max(least, room), most);
          }(),
        };
    // A layout that finds the box cached leaves the turned size it had.
    engine.setSize(node, engine.height(node), engine.width(node));
    layout(
      node,
      inline + turnedMetrics.extraWidth,
      forcedWidth: inline + turnedMetrics.extraWidth,
      forcedHeight: switch (setWidth) {
        final width? => width + turnedMetrics.extraHeight,
        null => null,
      },
      bfcRoot: true,
      isRoot: isRoot,
      turnedStyle: turned,
    );
    final turnedWidth = engine.width(node);
    final turnedHeight = engine.height(node);
    engine.setSize(node, turnedHeight, turnedWidth);
    store.marginTop[node] = metrics.marginTop;
    store.marginBottom[node] = metrics.marginBottom;
    store.marginTopNegative[node] = math.min(metrics.marginTop, 0.0);
    store.marginBottomNegative[node] = math.min(metrics.marginBottom, 0.0);
    store.collapsesThrough[node] = 0;
    store.baseline[node] = double.nan;
    store.lastBaseline[node] = double.nan;
    store.overflowRight[node] = turnedHeight;
    store.overflowBottom[node] = turnedWidth;
    _resolveHorizontalMargins(
      node,
      metrics,
      containingWidth,
      turnedHeight,
      forcedWidth != null || shrinkToFit,
    );
    _applyRelativeOffset(node, style, containingWidth, containingHeight);
  }

  /// The height `column-fill: auto` fills each column of [style] to: the
  /// box's set height, or its maximum, or all of its content in the first
  /// column when it has neither, as Chrome fills them.
  static double _columnFillHeight(
    ComputedStyle style,
    double? definiteHeight,
    BoxMetrics metrics,
  ) {
    if (definiteHeight != null) return definiteHeight;
    if (style.kindOf(Prop.maxHeight) != ValueKind.length) {
      return double.infinity;
    }
    final edges = switch (style.keywordOf(Prop.boxSizing) == Kw.borderBox) {
      true =>
        metrics.borderTop +
            metrics.paddingTop +
            metrics.paddingBottom +
            metrics.borderBottom,
      false => 0.0,
    };
    return math.max(0, style.lengthOf(Prop.maxHeight, 0) - edges);
  }

  /// How far the inside marker of the list item [node] reaches above and
  /// below the baseline of its first line, as a box of its own style on it,
  /// or `null` when it reaches no further than the item's text or is
  /// outside, where it moves the line down instead (see [_markerLead]): a
  /// picture's bottom stands on the baseline.
  BoxExtent? _markerBox(int node, ComputedStyle style) {
    final marker = _marker(node, style);
    if (marker == null || !marker.inside) return null;
    final text = engine.text.freshBoxes.box(style);
    if (marker.ascent <= text.ascent && marker.descent <= text.descent) {
      return null;
    }
    return (ascent: marker.ascent, descent: marker.descent);
  }

  /// How far an outside marker of the list item [node] reaches higher above
  /// the baseline than a line of the item's text does: Chrome moves the
  /// line it stands on down that far, and what stands on the line with it.
  /// Zero for none.
  double _markerLead(int node, ComputedStyle style) {
    final ascent = _outsideMarkerAscent(node, style);
    final text = engine.text.freshBoxes.box(style).ascent;
    if (ascent > text) return ascent - text;
    return 0;
  }

  /// How far an outside marker of the list item [node] reaches above the
  /// baseline it stands on, or NaN for none.
  double _outsideMarkerAscent(int node, ComputedStyle style) =>
      switch (_marker(node, style)) {
        (:final ascent, descent: _, inside: false) => ascent,
        _ => double.nan,
      };

  /// The box the marker of the list item [node] makes about its baseline
  /// in its own style, and whether it is inside the line, or `null` for
  /// none.
  ({double ascent, double descent, bool inside})? _marker(
    int node,
    ComputedStyle style,
  ) {
    final rule = engine.styles.markerOf(node);
    final content = rule?.content;
    if (content != null && content.isEmpty) return null;
    final picture = switch (content) {
      null => ListMarker.imageSize(engine.replaced, style, engine.arena.atoms),
      _ => null,
    };
    final drawn = picture != null || content != null;
    if (!drawn && ListMarker.typeOf(style) == Kw.none) return null;
    final lines = engine.text.freshBoxes;
    final own = switch (picture) {
      final size? => (ascent: size.height, descent: 0.0),
      null => lines.box(rule?.style ?? style),
    };
    final inside = switch (picture) {
      null =>
        ListMarker.isInside(style) ||
            ListMarker.insideTextOf(engine, node, style) != null,
      _ => style.keywordOf(Prop.listStylePosition) == Kw.inside,
    };
    return (ascent: own.ascent, descent: own.descent, inside: inside);
  }

  /// Whether a block child of [style] gives a list item's marker its first
  /// baseline, so the marker may move it down: a block container, or a
  /// flex, grid or table box, by the baseline of its first line or row.
  static bool _takesMarker(ComputedStyle style) => switch (style.display) {
    Kw.block || Kw.listItem || Kw.flowRoot => true,
    Kw.flex || Kw.grid || Kw.table => true,
    _ => false,
  };

  /// Whether a block comes in [children] before any text or inline box, or
  /// nothing does: past boxes out of flow, floats and collapsible spaces.
  bool _blockComesFirst(List<int> children) {
    for (final child in children) {
      switch (engine.classify(child)) {
        case FlowKind.block:
          return true;
        case FlowKind.inline when !engine.isCollapsibleBlank(child):
          return false;
        default:
          continue;
      }
    }
    return true;
  }

  /// Whether [node] holds a block in its flow, under which a marker with no
  /// line keeps to the item's own line height.
  bool _holdsBlock(int node) {
    for (final child in engine.flowChildren(node)) {
      if (engine.classify(child) == FlowKind.block) return true;
    }
    return false;
  }

  /// Whether the list item [node] shows a marker outside its lines.
  bool _hasOutsideMarker(int node) {
    final style = engine.style(node);
    if (ListMarker.isInside(style)) return false;
    if (ListMarker.hasInsideImage(style)) return false;
    if (ListMarker.insideTextOf(engine, node, style) != null) return false;
    final content = engine.styles.markerOf(node)?.content;
    if (content != null) return content.isNotEmpty;
    return ListMarker.typeOf(style) != Kw.none;
  }

  /// The width over height of `aspect-ratio`, or `null` for `auto`.
  double? aspectRatio(ComputedStyle style) {
    final atom = style.rawAtom(Prop.aspectRatio);
    if (atom < 0) return null;
    final text = engine.arena.atoms.resolve(atom).toLowerCase();
    final numbers = RegExp(r'[\d.]+')
        .allMatches(text)
        .map((match) => double.tryParse(match.group(0) ?? ''))
        .toList();
    if (numbers.isEmpty) return null;
    final first = numbers.first;
    if (first == null || first <= 0) return null;
    if (numbers.length == 1) return first;
    final second = numbers[1];
    if (second == null || second <= 0) return null;
    return first / second;
  }

  /// Whether the `aspect-ratio` of [style] is the border box's: under
  /// `box-sizing: border-box` and without `auto`, which makes it the
  /// content box's whatever the box sizing, as Chrome reads it.
  bool ratioSizesBorderBox(ComputedStyle style) {
    if (!style.sizesBorderBox) return false;
    final atom = style.rawAtom(Prop.aspectRatio);
    if (atom < 0) return false;
    return !engine.arena.atoms.resolve(atom).toLowerCase().contains('auto');
  }

  /// The content height [ratio] gives a box of [style] [borderBoxWidth]
  /// wide, [contentWidth] inside, [extraHeight] of padding and borders
  /// down: from its border box or its content box, as
  /// [ratioSizesBorderBox] says.
  double _ratioHeight(
    ComputedStyle style,
    double ratio,
    double borderBoxWidth,
    double contentWidth,
    double extraHeight,
  ) => switch (ratioSizesBorderBox(style)) {
    true => math.max(0.0, borderBoxWidth / ratio - extraHeight),
    false => contentWidth / ratio,
  };

  /// The baseline of the table [table] from its border box: that of the
  /// first cell of its first row that has one, as a table stands in a line
  /// or a row of flex items; `NaN` when no cell has a line. Cells straight
  /// in the table before any row element make its first row, as the
  /// anonymous row CSS wraps them in.
  double _firstRowBaseline(int table) {
    final arena = engine.arena;
    var cellsFirst = false;
    for (final child in engine.flowChildren(table)) {
      if (!arena.isElement(child)) continue;
      final display = engine.style(child).display;
      if (display == Kw.tableCell) {
        cellsFirst = true;
        final own = engine.store.baseline[child];
        if (own.isNaN) continue;
        final top = engine.borderBoxInDocument(table).top;
        return engine.borderBoxInDocument(child).top - top + own;
      }
      if (display != Kw.tableRow) continue;
      if (cellsFirst) return double.nan;
      final top = engine.borderBoxInDocument(table).top;
      for (final cell in engine.flowChildren(child)) {
        if (!arena.isElement(cell)) continue;
        if (engine.style(cell).display != Kw.tableCell) continue;
        final own = engine.store.baseline[cell];
        if (own.isNaN) continue;
        return engine.borderBoxInDocument(cell).top - top + own;
      }
      return double.nan;
    }
    return double.nan;
  }

  void _recordItems(int node, List<int> items, List<int> floating) {
    final store = engine.store;
    switch (items.isEmpty) {
      case true:
        store.paintItems.remove(node);
      case false:
        store.paintItems[node] = items;
    }
    switch (floating.isEmpty) {
      case true:
        store.outOfFlow.remove(node);
      case false:
        store.outOfFlow[node] = floating;
    }
  }

  /// Records again how far the content reaches for every box above [moved],
  /// deepest first, once out-of-flow boxes inside them were laid out.
  void refreshOverflowAbove(List<int> moved) {
    if (moved.isEmpty) return;
    final arena = engine.arena;
    bool isBox(int node) =>
        node != DocumentArena.noNode && arena.isElement(node);
    int depthOf(int node) {
      var depth = 0;
      for (
        var cursor = node;
        isBox(cursor);
        cursor = arena.flatParent(cursor)
      ) {
        depth++;
      }
      return depth;
    }

    final depths = <int, int>{};
    for (final node in moved) {
      var cursor = arena.flatParent(node);
      while (isBox(cursor) && !depths.containsKey(cursor)) {
        depths[cursor] = depthOf(cursor);
        cursor = arena.flatParent(cursor);
      }
    }
    final boxes = depths.keys.toList()
      ..sort((a, b) => (depths[b] ?? 0).compareTo(depths[a] ?? 0));
    for (final box in boxes) {
      _recordOverflow(box, engine.style(box));
    }
  }

  /// Records how far the content of [node] reaches past its border box.
  void _recordOverflow(int node, ComputedStyle style) {
    final store = engine.store;
    final clips = style.clipsContent;
    // Content is measured against the padding box, so a border alone never
    // makes a box scrollable.
    final edges = BoxMetrics(style, engine.width(node), engine.units);
    var right = engine.width(node) - edges.borderRight;
    var bottom = engine.height(node) - edges.borderBottom;
    var flowRight = right;
    var flowBottom = bottom;
    // What scrolls: the out-of-flow boxes placed against a block outside
    // this one are left out (see [ScrollOverflow]). With none on the page
    // and none held here, it is what the box shows.
    final floating = store.outOfFlow[node];
    final gathers = store.escapingReach.isNotEmpty || floating != null;
    final scroll = switch (gathers) {
      true => _scroll..begin(node, style, right, bottom),
      false => null,
    };
    // A box that scrolls on its own scrolls over its in-flow content's
    // margin boxes and lines and its padding past them, as Chrome counts
    // its scrollable overflow; the root and the body scroll the view.
    final padsEnd =
        style.isScrollContainer &&
        !_scrollsView(node) &&
        !_isMultiColumn(style);
    var inflowRight = double.negativeInfinity;
    var inflowBottom = double.negativeInfinity;
    var escapes = 0;
    // The painter stops at the first item below the view, which holds only
    // while items come in vertical order; grid areas, `order` and reversed
    // flex directions can put a later one higher up.
    var lowestTop = double.negativeInfinity;
    var outOfOrder = false;
    final items = store.paintItems[node];
    if (items != null) {
      for (final item in items) {
        if (item >= 0) {
          // Looked up once: each of the reaches below asked for it.
          final itemStyle = engine.style(item);
          final empty = _isEmptyBox(item);
          if (!empty) {
            final moved = _transformedExtent(item, itemStyle);
            final reachRight = _extentRight(item, moved);
            final reachBottom = _extentBottom(item, moved);
            right = math.max(right, reachRight);
            bottom = math.max(bottom, reachBottom);
            scroll?.addInFlow(
              item,
              itemStyle,
              reachRight: reachRight,
              reachBottom: reachBottom,
              empty: false,
            );
            final holdsOutOfFlow = _holdsOutOfFlow(item);
            flowRight = math.max(
              flowRight,
              switch (holdsOutOfFlow) {
                true => _flowExtentRight(item, itemStyle, moved),
                false => reachRight,
              },
            );
            flowBottom = math.max(
              flowBottom,
              switch (holdsOutOfFlow) {
                true => _flowExtentBottom(item, itemStyle, moved),
                false => reachBottom,
              },
            );
            if (padsEnd && !itemStyle.isOutOfFlow) {
              inflowRight = math.max(inflowRight, _marginRight(item));
              inflowBottom = math.max(inflowBottom, _marginBottom(item));
            }
          } else {
            // What leaves an empty box still reaches its containing block.
            scroll?.addInFlow(
              item,
              itemStyle,
              reachRight: 0,
              reachBottom: 0,
              empty: true,
            );
          }
          escapes |= _escapes(item, itemStyle, inFlow: true);
          if (!itemStyle.isFloat) {
            final top = engine.y(item);
            if (top < lowestTop - 0.5) outOfOrder = true;
            lowestTop = math.max(lowestTop, top);
          }
          continue;
        }
        final run = store.runs[node]?[-1 - item];
        if (run == null) continue;
        if (run.y < lowestTop - 0.5) outOfOrder = true;
        lowestTop = math.max(lowestTop, run.y);
        right = math.max(right, run.x + run.layoutWidth);
        bottom = math.max(bottom, run.y + run.height);
        scroll?.add(run.x + run.layoutWidth, run.y + run.height);
        flowRight = math.max(flowRight, run.x + run.layoutWidth);
        flowBottom = math.max(flowBottom, run.y + run.height);
        if (padsEnd) {
          inflowRight = math.max(inflowRight, run.x + run.layoutWidth);
          inflowBottom = math.max(inflowBottom, run.y + run.height);
        }
        for (final atomic in run.atomics) {
          final atomicStyle = engine.style(atomic);
          if (padsEnd && !atomicStyle.isOutOfFlow) {
            inflowRight = math.max(inflowRight, _marginRight(atomic));
            inflowBottom = math.max(inflowBottom, _marginBottom(atomic));
          }
          final moved = _transformedExtent(atomic, atomicStyle);
          final reachRight = _extentRight(atomic, moved);
          final reachBottom = _extentBottom(atomic, moved);
          right = math.max(right, reachRight);
          bottom = math.max(bottom, reachBottom);
          scroll?.addInFlow(
            atomic,
            atomicStyle,
            reachRight: reachRight,
            reachBottom: reachBottom,
            empty: false,
          );
          final holdsOutOfFlow = _holdsOutOfFlow(atomic);
          flowRight = math.max(
            flowRight,
            switch (holdsOutOfFlow) {
              true => _flowExtentRight(atomic, atomicStyle, moved),
              false => reachRight,
            },
          );
          flowBottom = math.max(
            flowBottom,
            switch (holdsOutOfFlow) {
              true => _flowExtentBottom(atomic, atomicStyle, moved),
              false => reachBottom,
            },
          );
          escapes |= _escapes(atomic, atomicStyle, inFlow: true);
        }
      }
    }
    if (floating != null) {
      for (final child in floating) {
        final childStyle = engine.style(child);
        escapes |= _escapes(child, childStyle, inFlow: false);
        if (childStyle.position == Kw.fixed && engine.isViewportFixed(child)) {
          continue;
        }
        final moved = _transformedExtent(child, childStyle);
        final reachRight = _extentRight(child, moved);
        final reachBottom = _extentBottom(child, moved);
        right = math.max(right, reachRight);
        bottom = math.max(bottom, reachBottom);
        scroll?.addOutOfFlow(
          child,
          childStyle,
          reachRight: reachRight,
          reachBottom: reachBottom,
        );
      }
    }
    if (padsEnd) {
      right = math.max(right, inflowRight + edges.paddingRight);
      bottom = math.max(bottom, inflowBottom + edges.paddingBottom);
      scroll?.add(
        inflowRight + edges.paddingRight,
        inflowBottom + edges.paddingBottom,
      );
    }
    // Columns put children side by side, out of the vertical order the
    // painter's early exit relies on; only this box's own list is affected.
    final unordered = switch (outOfOrder || _isMultiColumn(style)) {
      true => LayoutStore.escapesUnordered,
      false => 0,
    };
    store.escapes[node] = escapes | unordered;
    switch (scroll) {
      case final gathered?:
        gathered.finish();
      case null:
        store.contentRight[node] = right;
        store.contentBottom[node] = bottom;
    }
    store.flowRight[node] = flowRight;
    store.flowBottom[node] = flowBottom;
    // A clipping box shows nothing past its own edge to the parent's culling.
    store.overflowRight[node] = switch (clips) {
      true => engine.width(node),
      false => right,
    };
    store.overflowBottom[node] = switch (clips) {
      true => engine.height(node),
      false => bottom,
    };
  }

  /// The escape bits [child] adds to the box that holds it, when it or
  /// something below it can sit outside that box in a way the overflow
  /// extents do not describe.
  int _escapes(int child, ComputedStyle style, {required bool inFlow}) {
    final store = engine.store;
    final below = store.escapes[child] & ~LayoutStore.escapesUnordered;
    final tiny = engine.width(child) <= 1 && engine.height(child) <= 1;
    final moves =
        style.position == Kw.fixed ||
        style.hasTransform ||
        (!tiny && engine.y(child) + store.offsetY[child] < 0);
    if (below == 0 && !moves) return 0;
    return switch (inFlow) {
      true => LayoutStore.escapesCull | LayoutStore.escapesSkip,
      false => LayoutStore.escapesCull,
    };
  }

  /// The right edge of [child]'s margin box where the flow put it, before a
  /// relative offset or a transform moves it.
  double _marginRight(int child) =>
      engine.x(child) + engine.width(child) + engine.store.marginRight[child];

  double _marginBottom(int child) =>
      engine.y(child) + engine.height(child) + engine.store.marginBottom[child];

  /// Whether [node] is the root or the body, whose `overflow` the view
  /// takes.
  bool _scrollsView(int node) {
    final tag = engine.arena.tagAtom[node];
    return tag == Atoms.html || tag == Atoms.body;
  }

  /// Whether [child] is a box with no area and nothing overflowing it, such
  /// as an empty paragraph after a margin: it adds no scrollable overflow,
  /// wherever its margins put it.
  bool _isEmptyBox(int child) {
    final store = engine.store;
    final width = engine.width(child);
    final height = engine.height(child);
    final empty = width <= 0 || height <= 0;
    return empty &&
        store.overflowRight[child] <= width &&
        store.overflowBottom[child] <= height;
  }

  /// The right edge [child] and what overflows it reach, where [moved], its
  /// [_transformedExtent] worked out once for all its edges, puts them when
  /// it has a transform.
  double _extentRight(int child, ({double right, double bottom})? moved) =>
      switch (moved) {
        final reach? => reach.right,
        null =>
          engine.x(child) +
              engine.store.offsetX[child] +
              math.max(engine.width(child), engine.store.overflowRight[child]),
      };

  /// Whether what [child] reaches differs from what it holds in flow, which
  /// is so when out-of-flow boxes in it reach past it or it clips them.
  bool _holdsOutOfFlow(int child) {
    final store = engine.store;
    return store.flowRight[child] != store.overflowRight[child] ||
        store.flowBottom[child] != store.overflowBottom[child];
  }

  /// [_extentRight] of what [child] holds in flow: a box that clips shows
  /// its own edge, and out-of-flow boxes inside it are not counted.
  double _flowExtentRight(
    int child,
    ComputedStyle style,
    ({double right, double bottom})? moved,
  ) => switch (moved) {
    final reach? => reach.right,
    null =>
      engine.x(child) +
          engine.store.offsetX[child] +
          math.max(engine.width(child), _flowReachRight(child, style)),
  };

  double _flowExtentBottom(
    int child,
    ComputedStyle style,
    ({double right, double bottom})? moved,
  ) => switch (moved) {
    final reach? => reach.bottom,
    null =>
      engine.y(child) +
          engine.store.offsetY[child] +
          math.max(engine.height(child), _flowReachBottom(child, style)),
  };

  double _flowReachRight(int child, ComputedStyle style) =>
      switch (style.clipsContent) {
        true => engine.width(child),
        false => engine.store.flowRight[child],
      };

  double _flowReachBottom(int child, ComputedStyle style) =>
      switch (style.clipsContent) {
        true => engine.height(child),
        false => engine.store.flowBottom[child],
      };

  double _extentBottom(int child, ({double right, double bottom})? moved) =>
      switch (moved) {
        final reach? => reach.bottom,
        null =>
          engine.y(child) +
              engine.store.offsetY[child] +
              math.max(
                engine.height(child),
                engine.store.overflowBottom[child],
              ),
      };

  /// Where the box [child] and what overflows it end up once its transform
  /// moves them, in the coordinates of the box that holds it, or `null` when
  /// it has no transform. A transformed box adds the place it is drawn at to
  /// the scrollable overflow, not the place it was laid out at; one drawn
  /// with no area reaches nowhere (negative infinity).
  ({double right, double bottom})? _transformedExtent(
    int child,
    ComputedStyle style,
  ) {
    if (!style.hasTransform) return null;
    final store = engine.store;
    final width = math.max(engine.width(child), store.overflowRight[child]);
    final height = math.max(engine.height(child), store.overflowBottom[child]);
    final left = engine.x(child) + store.offsetX[child];
    final top = engine.y(child) + store.offsetY[child];
    final matrix = engine.boxTransform(
      child,
      style,
      left: left,
      top: top,
      width: engine.width(child),
      height: engine.height(child),
    );
    if (matrix == null) return null;
    final corners = [
      matrix.apply(left, top),
      matrix.apply(left + width, top),
      matrix.apply(left, top + height),
      matrix.apply(left + width, top + height),
    ];
    final right = corners.map((corner) => corner.$1).reduce(math.max);
    final bottom = corners.map((corner) => corner.$2).reduce(math.max);
    final across = right - corners.map((corner) => corner.$1).reduce(math.min);
    final down = bottom - corners.map((corner) => corner.$2).reduce(math.min);
    // Flattened to a line or a point, as by scale(0), it adds nothing, as
    // in Chrome: no edge it reaches counts.
    if (across < _flat || down < _flat) {
      return (right: double.negativeInfinity, bottom: double.negativeInfinity);
    }
    return (right: right, bottom: bottom);
  }

  /// How thin a transformed box may be drawn before it counts as having no
  /// area at all.
  static const double _flat = 1e-6;

  /// Takes the runs [node] had away before its layout now. With [keep],
  /// for block flow, they wait in [LayoutStore.lastRuns] with their
  /// paragraphs, for a new run to keep one as it is or start from its
  /// lines; [_forgetReplaced] lets go of the rest after.
  void _forgetRuns(int node, {required bool keep}) {
    final store = engine.store;
    final old = store.runs.remove(node);
    if (old == null) return;
    if (keep) {
      store.lastRuns[node] = old;
      return;
    }
    for (final run in old) {
      engine.inline.forget(run);
    }
  }

  /// Lets go of the paragraphs of the runs [node] had before that its
  /// layout now did not keep.
  void _forgetReplaced(int node) {
    final store = engine.store;
    final old = store.lastRuns.remove(node);
    if (old == null) return;
    final kept = store.runs[node] ?? const <InlineRun>[];
    for (final run in old) {
      if (!kept.contains(run)) engine.inline.forget(run);
    }
  }

  /// The run [node] had for the same [items], kept as it is for [width]
  /// when nothing in it changed and its lines break the same.
  /// Chrome balances paragraphs of at most this many lines.
  static const int _balancedLines = 6;

  /// [run] broken into lines as even as keeps their number, as
  /// `text-wrap: balance` asks: laid out again at the narrowest width,
  /// found by halving, at which it grows no taller and no word overflows.
  InlineRun _balanced(
    int node,
    List<int> items,
    InlineRun run,
    double width,
    double indent,
    double breakIndent,
  ) {
    if (run.balanced || run.scoreBalanced || run.width != width) return run;
    if (run.blockStyle?.textAlign == Kw.justify) return run;
    final lines = switch (run.plainLines > 0) {
      true => run.plainLines,
      false => engine.paragraphs[run.id]?.numberOfLines ?? 0,
    };
    if (lines < 2 || lines > _balancedLines) return run;
    var best = run;
    var low = width / lines;
    var high = width;
    while (high - low > 0.5) {
      final middle = (low + high) / 2;
      final trial = engine.inline.layoutRun(
        node,
        items,
        middle,
        indent: indent,
        breakIndent: breakIndent,
        marker: run.marker,
        scoreBalance: false,
      );
      if (trial == null) break;
      final fits =
          trial.height <= run.height + 0.5 && trial.layoutWidth <= middle + 0.5;
      if (!fits) {
        engine.inline.forget(trial);
        low = middle;
        continue;
      }
      if (!identical(best, run)) engine.inline.forget(best);
      best = trial;
      high = middle;
    }
    if (identical(best, run)) return run;
    engine.inline.forget(run);
    return best
      ..width = width
      ..balanced = true;
  }

  /// How far the lines of a balanced [run] move to sit where `text-align`
  /// puts them in the block [width] wide rather than in the narrower width
  /// they were broken at.
  static double _balancedOffset(
    InlineRun run,
    ComputedStyle style,
    double width,
  ) {
    if (!run.balanced) return 0;
    final room = width - run.layoutWidth;
    return switch (style.textAlign) {
      Kw.center || Kw.webkitCenter => room / 2,
      Kw.right || Kw.end || Kw.webkitRight => room,
      _ => 0,
    };
  }

  /// How far left of the content box the lines of [run] start in a block
  /// of [style] that reads from the right: a paragraph laid out wider than
  /// its lines for a piece that does not fit overflows past their end, the
  /// left, as Chrome starts every line at the right edge.
  static double _rtlOverflow(InlineRun run, ComputedStyle style) {
    final past = run.layoutWidth - run.width;
    if (past <= 0) return 0;
    return switch (style.keywordOf(Prop.direction)) {
      Kw.rtl => past,
      _ => 0,
    };
  }

  InlineRun? _keptRun(
    int node,
    List<int> items,
    double width,
    double indent,
    double breakIndent,
    BoxExtent? marker,
  ) {
    final old = engine.store.lastRuns[node];
    if (old == null || items.isEmpty) return null;
    for (final run in old) {
      final candidate =
          run.items.length == items.length &&
          run.items.first == items.first &&
          run.marker == marker;
      if (!candidate) continue;
      return engine.inline.reuse(
        run,
        node,
        items,
        width,
        indent,
        breakIndent,
      );
    }
    return null;
  }

  /// The run [node] had before for the same [items], if it holds enough
  /// atomic boxes that the new one may start from its lines.
  InlineRun? _previousRun(int node, List<int> items, double width) {
    final old = engine.store.lastRuns[node];
    if (old == null || items.isEmpty) return null;
    for (final run in old) {
      final same =
          run.width == width &&
          run.items.length == items.length &&
          run.items.first == items.first &&
          run.lineTops.isNotEmpty;
      if (same) return run;
    }
    return null;
  }

  bool _isCached(
    int node,
    double containingWidth,
    double? forcedWidth,
    double? forcedHeight,
    double? containingHeight,
    bool shrinkToFit,
  ) {
    final store = engine.store;
    if (engine.arena.dirtyFlags[node] & DirtyFlags.layout != 0) return false;
    // Something below was estimated, so the box is laid out again, unless
    // that lies past a view of its own.
    final deferral = engine.deferral;
    final partial = deferral.isPartial(node);
    if (partial && !deferral.keepsOwnView(node, engine.style(node))) {
      return false;
    }
    final flags = store.cacheFlags[node];
    if (flags & LayoutStore.cacheValid == 0) return false;
    final wasShrink = flags & LayoutStore.cacheShrink != 0;
    if (wasShrink != shrinkToFit) return false;
    final anyWidth = flags & LayoutStore.cacheWidthFree != 0;
    return (anyWidth || _same(store.cacheWidth[node], containingWidth)) &&
        _same(store.cacheForcedWidth[node], forcedWidth) &&
        _same(store.cacheForcedHeight[node], forcedHeight) &&
        _same(store.cacheContainingHeight[node], containingHeight);
  }

  void _remember(
    int node,
    double containingWidth,
    double? forcedWidth,
    double? forcedHeight,
    double? containingHeight,
    bool shrinkToFit,
    bool floatFree, {
    bool widthFree = false,
  }) {
    final store = engine.store;
    store.cacheWidth[node] = containingWidth;
    store.cacheForcedWidth[node] = forcedWidth ?? double.nan;
    store.cacheForcedHeight[node] = forcedHeight ?? double.nan;
    store.cacheContainingHeight[node] = containingHeight ?? double.nan;
    store.cacheFlags[node] =
        LayoutStore.cacheValid |
        switch (shrinkToFit) {
          true => LayoutStore.cacheShrink,
          false => 0,
        } |
        switch (floatFree) {
          true => LayoutStore.cacheFloatFree,
          false => 0,
        } |
        switch (widthFree) {
          true => LayoutStore.cacheWidthFree,
          false => 0,
        };
  }

  /// Whether laying [node] out read nothing of its containing block's
  /// width: a box of a set width, given one, or a picture of its own size,
  /// that sits where it is put (shrink-to-fit or forced, so no auto margin
  /// takes up the room left) and holds no percentage of that width. A row of
  /// pictures in a box that narrows by a pixel then measures none of them
  /// again.
  bool _readsNoContainingWidth(
    int node,
    ComputedStyle style,
    ReplacedBox? replaced, {
    required double? forcedWidth,
    required bool shrinkToFit,
  }) {
    if (forcedWidth == null && !shrinkToFit) return false;
    final ownWidth =
        style.kindOf(Prop.width) == ValueKind.length &&
        style.percentOf(Prop.width) == 0;
    final pictureWidth =
        replaced != null &&
        style.kindOf(Prop.width) != ValueKind.keyword &&
        !engine.intrinsic.fillsContainer(node, style);
    final decided = forcedWidth != null || ownWidth || pictureWidth;
    if (!decided) return false;
    for (final prop in _widthPercentProps) {
      if (style.percentOf(prop) != 0) return false;
    }
    return true;
  }

  static const List<int> _widthPercentProps = [
    Prop.width,
    Prop.minWidth,
    Prop.maxWidth,
    Prop.marginLeft,
    Prop.marginRight,
    Prop.marginTop,
    Prop.marginBottom,
    Prop.paddingLeft,
    Prop.paddingRight,
    Prop.paddingTop,
    Prop.paddingBottom,
    Prop.left,
    Prop.right,
  ];

  static final Float32List _narrow = Float32List(1);

  /// Whether the single-precision [stored] input is what [wanted] becomes
  /// when stored, so a fractional width still finds its cached layout.
  static bool _same(double stored, double? wanted) {
    if (wanted == null) return stored.isNaN;
    _narrow[0] = wanted;
    return stored == _narrow[0];
  }

  /// How far from the start of the content an empty line's position stands
  /// under the text-align of [style], in a block [contentWidth] wide.
  static double _emptyLineOffset(ComputedStyle style, double contentWidth) {
    final rtl = style.keywordOf(Prop.direction) == Kw.rtl;
    final startEdge = switch (rtl) {
      true => contentWidth,
      false => 0.0,
    };
    final endEdge = switch (rtl) {
      true => 0.0,
      false => contentWidth,
    };
    return switch (style.textAlign) {
      Kw.left || Kw.webkitLeft => 0.0,
      Kw.right || Kw.webkitRight => contentWidth,
      Kw.center || Kw.webkitCenter => contentWidth / 2,
      Kw.end => endEdge,
      _ => startEdge,
    };
  }

  /// Whether [style] was inline-level before absolute positioning made it
  /// a block, so its static position is where it would stand in a line.
  static bool _wasInline(ComputedStyle style) =>
      style.numberOf(Prop.inlineOrigin) == 1;

  /// The boxes out of flow inside the inline boxes of [items], past
  /// further inline boxes but not into atomic ones, which hold their own.
  List<int> _outOfFlowInside(List<int> items) {
    final found = <int>[];
    final arena = engine.arena;
    void visit(int node) {
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (arena.isElement(child)) {
          final style = engine.style(child);
          if (style.isOutOfFlow && !style.isDisplayNone) {
            found.add(child);
          } else if (style.display == Kw.inline) {
            visit(child);
          }
        }
        child = arena.flatNextSibling(child);
      }
    }

    for (final item in items) {
      if (!arena.isElement(item)) continue;
      if (engine.style(item).display == Kw.inline) visit(item);
    }
    return found;
  }

  /// Whether [node] is a picture that did not load and is given both its
  /// sizes, so it keeps its box.
  bool _isBrokenSizedPicture(int node, ComputedStyle style) =>
      engine.arena.tagAtom[node] == Atoms.img &&
      engine.replaced.isBroken(node) &&
      BrokenAlt.isSized(engine, node, style);

  /// Whether [node], a picture whose height follows its ratio, is a picture
  /// that did not load and holds the box of its icon, 20px tall, which its
  /// automatic minimum height keeps, as Chrome lays out its fallback: no
  /// `alt` text, height and min-height auto, a max-height that is no
  /// percentage, and [specifiedWidth] wide enough to show the icon.
  bool _holdsIconBox(int node, ComputedStyle style, double specifiedWidth) {
    if (engine.arena.tagAtom[node] != Atoms.img) return false;
    if (specifiedWidth < BrokenAlt.iconWithOffset) return false;
    if (!style.isAuto(Prop.height) || !style.isAuto(Prop.minHeight)) {
      return false;
    }
    if (_isPercentage(style, Prop.maxHeight)) return false;
    if (_hintsSize(node, Atoms.height, style)) return false;
    if (!engine.replaced.isBroken(node)) return false;
    return BrokenAlt.textOf(engine, node).isEmpty;
  }

  /// Whether [node] is the body of a page in quirks mode with no height of
  /// its own, which stands at least as tall as the view leaves it.
  bool _fillsView(int node, ComputedStyle style) {
    if (!engine.styles.quirksMode || engine.arena.tagAtom[node] != Atoms.body) {
      return false;
    }
    final root = engine.rootElement();
    final inFlow = !style.isFloat && !style.isOutOfFlow;
    return inFlow &&
        engine.arena.flatParent(node) == root &&
        style.isAuto(Prop.height);
  }

  /// The border-box height the view leaves the body: its height less the
  /// root's margins, borders and padding and the body's [margins].
  double _viewRoom(double margins) {
    final root = BoxMetrics(
      engine.style(engine.rootElement()),
      engine.viewportWidth,
      engine.units,
    );
    return engine.viewportHeight -
        root.marginHeight -
        root.extraHeight -
        margins;
  }

  double _borderBoxWidth(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    ReplacedBox? replaced,
    double containingWidth,
    double? forcedWidth,
    bool shrinkToFit,
    bool borderBox,
    double? definiteHeight,
    double insetWidth,
  ) {
    if (forcedWidth != null) return forcedWidth;
    final room = math.max(
      0.0,
      containingWidth - insetWidth - metrics.marginWidth,
    );
    final extra = metrics.extraWidth;
    if (style.kindOf(Prop.width) == ValueKind.length) {
      final specified = style.lengthOf(Prop.width, containingWidth);
      return switch (borderBox) {
        true => specified,
        false => specified + extra - metrics.gutter,
      };
    }
    if (style.kindOf(Prop.width) == ValueKind.keyword) {
      final minimum = engine.intrinsic.minContent(node);
      final maximum = engine.intrinsic.maxContent(node);
      switch (style.keywordOf(Prop.width)) {
        case Kw.minContent:
          return minimum;
        case Kw.maxContent:
          return maximum;
        case Kw.fitContent:
          return math.min(math.max(minimum, room), maximum);
      }
    }
    if (replaced != null) {
      if (engine.isBrokenBlockPicture(node, style)) {
        // Without a width of its own it takes the room there is, or fits
        // what its fallback holds within that room where it shrinks to fit.
        final widthGiven = BrokenAlt.givesSize(
          engine.arena,
          engine.sizedBy(node),
          Atoms.width,
          style: style,
        );
        if (!widthGiven && !shrinkToFit) {
          return math.max(0.0, containingWidth - metrics.marginWidth);
        }
        if (!widthGiven) {
          final minimum = engine.intrinsic.minContent(node);
          final maximum = engine.intrinsic.maxContent(node);
          return math.min(math.max(minimum, room), maximum);
        }
      }
      // A width attribute is a width of its own, as a presentational
      // hint: a CSS height leaves it as it is, as in Chrome.
      final widthGiven = _hintsSize(node, Atoms.width, style);
      if (replaced.ratio &&
          definiteHeight != null &&
          replaced.height > 0 &&
          !widthGiven) {
        // An `aspect-ratio` of the border box makes its border box so wide.
        if (aspectRatio(style) case final ratio?
            when ratioSizesBorderBox(style)) {
          return (definiteHeight + metrics.extraHeight) * ratio;
        }
        return definiteHeight * replaced.width / replaced.height + extra;
      }
      if (!widthGiven && engine.intrinsic.fillsContainer(node, style)) {
        return math.max(0.0, containingWidth - metrics.marginWidth);
      }
      return replaced.width + extra;
    }
    if (shrinkToFit) {
      final available = room;
      final maximum = engine.intrinsic.maxContent(node);
      final minimum = engine.intrinsic.minContent(node);
      // Percent padding counts as nothing in intrinsic sizes but takes its
      // share of the containing block when the box is laid out.
      final grown = switch (_hasPercentPadding(style)) {
        true => math.max(
          0.0,
          metrics.extraWidth - BoxMetrics(style, 0, engine.units).extraWidth,
        ),
        false => 0.0,
      };
      return math.min(math.max(minimum, available - grown), maximum) + grown;
    }
    return math.max(0.0, containingWidth - metrics.marginWidth);
  }

  /// Whether the [attribute] (width or height) of the image [node], or of
  /// the source it shows, gives it that side as a presentational hint does,
  /// which a CSS size on the other side leaves as it is, as in Chrome, and
  /// a CSS size on that side overrides. The
  /// size attributes of an svg or a frame give its own size and ratio
  /// instead.
  bool _hintsSize(int node, int attribute, ComputedStyle style) {
    final arena = engine.arena;
    if (arena.tagAtom[node] != Atoms.img) return false;
    // Any size CSS gives that side overrides the hint.
    final property = switch (attribute == Atoms.width) {
      true => Prop.width,
      false => Prop.height,
    };
    if (!style.isAuto(property)) return false;
    return BrokenAlt.givesSize(
      arena,
      engine.sizedBy(node),
      attribute,
      style: style,
    );
  }

  /// Whether the [attribute] (width or height) of [node] gives it that side
  /// as a presentational hint (HTML 15.4.3), so the side is not auto: a
  /// picture's as [_hintsSize] reads it, and a video's, frame's, embed's or
  /// object's own, unless CSS sizes that side or sets the attribute aside. A
  /// canvas's attributes size its drawing, not its box.
  bool hintsSize(int node, int attribute, ComputedStyle style) {
    final arena = engine.arena;
    final tag = arena.tagAtom[node];
    if (tag == Atoms.img) return _hintsSize(node, attribute, style);
    final hinted = switch (arena.atoms.resolve(tag)) {
      'video' || 'iframe' || 'embed' || 'object' => true,
      _ => false,
    };
    if (!hinted) return false;
    final property = switch (attribute == Atoms.width) {
      true => Prop.width,
      false => Prop.height,
    };
    if (!style.isAuto(property)) return false;
    return BrokenAlt.givesSize(arena, node, attribute, style: style);
  }

  /// Whether [node] is as wide as its content when its width is auto,
  /// whatever its display: a button never fills the line as a block does.
  bool _fitsContent(int node) => engine.arena.tagAtom[node] == Atoms.button;

  /// How justify-self, or the parent's justify-items for `auto`, places
  /// the in-flow block [node] of a block container, as Chrome places it:
  /// at the side or centre it names, no wider than its content when its
  /// width is auto, or `null` when it stretches as a block does.
  int? _selfAlignment(int node, ComputedStyle style) {
    if (style.isFloat || style.isOutOfFlow) return null;
    final parent = engine.arena.flatParent(node);
    if (parent == DocumentArena.noNode || !engine.arena.isElement(parent)) {
      return null;
    }
    final parentStyle = engine.style(parent);
    final inFlowLayout = switch (parentStyle.display) {
      Kw.block || Kw.flowRoot || Kw.listItem || Kw.inlineBlock => true,
      _ => false,
    };
    if (!inFlowLayout) return null;
    final own = style.keywordOf(Prop.justifySelf);
    final value = switch (own) {
      Kw.auto => parentStyle.keywordOf(Prop.justifyItems),
      _ => own,
    };
    return switch (value) {
      Kw.center ||
      Kw.start ||
      Kw.end ||
      Kw.left ||
      Kw.right ||
      Kw.flexStart ||
      Kw.flexEnd ||
      Kw.selfStart ||
      Kw.selfEnd => value,
      _ => null,
    };
  }

  static bool _hasPercentPadding(ComputedStyle style) =>
      style.percentOf(Prop.paddingLeft) != 0 ||
      style.percentOf(Prop.paddingRight) != 0;

  /// The border-box width a `min-content`, `max-content` or `fit-content`
  /// limit of [prop] stands for, or `null` when it holds a length or none. It
  /// is the width of the content, whatever width the box itself has.
  double? _keywordLimit(
    int node,
    ComputedStyle style,
    int prop,
    double containingWidth,
    double marginWidth,
    double extra,
  ) {
    if (style.kindOf(prop) != ValueKind.keyword) return null;
    final (content, widest) = engine.intrinsic.contentWidths(node);
    final minimum = content + extra;
    final maximum = widest + extra;
    final available = math.max(0.0, containingWidth - marginWidth);
    return switch (style.keywordOf(prop)) {
      Kw.minContent => minimum,
      Kw.maxContent => maximum,
      Kw.fitContent => math.min(math.max(minimum, available), maximum),
      _ => null,
    };
  }

  double _clampWidth(
    int node,
    ComputedStyle style,
    double borderBoxWidth,
    double containingWidth,
    double extra,
    double marginWidth,
    bool borderBox,
    bool applies,
  ) {
    if (!applies) return borderBoxWidth;
    var result = borderBoxWidth;
    if (style.kindOf(Prop.maxWidth) == ValueKind.length) {
      final limit = style.lengthOf(Prop.maxWidth, containingWidth);
      final asBorderBox = switch (borderBox) {
        true => limit,
        false => limit + extra,
      };
      result = math.min(result, asBorderBox);
    }
    if (_keywordLimit(
          node,
          style,
          Prop.maxWidth,
          containingWidth,
          marginWidth,
          extra,
        )
        case final limit?) {
      result = math.min(result, limit);
    }
    if (style.kindOf(Prop.minWidth) == ValueKind.length) {
      final limit = style.lengthOf(Prop.minWidth, containingWidth);
      final asBorderBox = switch (borderBox) {
        true => limit,
        false => limit + extra,
      };
      result = math.max(result, asBorderBox);
    }
    if (_keywordLimit(
          node,
          style,
          Prop.minWidth,
          containingWidth,
          marginWidth,
          extra,
        )
        case final limit?) {
      result = math.max(result, limit);
    }
    return result;
  }

  void _resolveHorizontalMargins(
    int node,
    BoxMetrics metrics,
    double containingWidth,
    double borderBoxWidth,
    bool skipAuto,
  ) {
    final store = engine.store;
    var left = metrics.marginLeft;
    var right = metrics.marginRight;
    final free = containingWidth - borderBoxWidth - left - right;
    final hasAuto = metrics.autoMarginLeft || metrics.autoMarginRight;
    final parent = engine.arena.flatParent(node);
    // In a block that reads from the right the left margin gives way when
    // the margins and the width are over-constrained, and the block's
    // overflow is to the left.
    final own = engine.style(node);
    final inFlow =
        !own.isFloat && own.position != Kw.absolute && own.position != Kw.fixed;
    final fromRight =
        inFlow &&
        parent != DocumentArena.noNode &&
        engine.style(parent).keywordOf(Prop.direction) == Kw.rtl;
    final selfAligned = _selfAlignment(node, own);
    if (!skipAuto && !hasAuto && selfAligned != null && free > 0) {
      // A block that justify-self places is moved by it, not by the text
      // alignment around it.
      final atEnd = switch (selfAligned) {
        Kw.end || Kw.flexEnd || Kw.selfEnd => !fromRight,
        Kw.start || Kw.flexStart || Kw.selfStart => fromRight,
        Kw.right => true,
        _ => false,
      };
      final before = switch ((selfAligned == Kw.center, atEnd)) {
        (true, _) => free / 2,
        (false, true) => free,
        (false, false) => 0.0,
      };
      store.marginLeft[node] = left + before;
      store.marginRight[node] = right + free - before;
      return;
    }
    if (!skipAuto && !hasAuto) {
      // `-webkit-center` and its kin, from `<center>` and `align`, move a
      // narrower block as auto margins would.
      final align = switch (parent == DocumentArena.noNode) {
        true => Kw.start,
        false => engine.style(parent).textAlign,
      };
      switch (align) {
        case Kw.webkitCenter when free > 0:
          left += free / 2;
          right += free / 2;
        case Kw.webkitRight when free > 0:
          left += free;
        case _ when fromRight:
          left += free;
      }
    }
    if (!skipAuto && hasAuto && free > 0) {
      final both = metrics.autoMarginLeft && metrics.autoMarginRight;
      left = switch ((both, metrics.autoMarginLeft)) {
        (true, _) => free / 2,
        (_, true) => free,
        _ => left,
      };
      right = switch ((both, metrics.autoMarginLeft)) {
        (true, _) => free / 2,
        (_, true) => right,
        _ => free,
      };
    }
    store.marginLeft[node] = left;
    store.marginRight[node] = right;
  }

  double? _definiteContentHeight(
    ComputedStyle style,
    double? forcedHeight,
    double? containingHeight,
    ReplacedBox? replaced,
    double extraHeight,
    bool borderBox,
  ) {
    if (forcedHeight != null) return math.max(0.0, forcedHeight - extraHeight);
    if (style.kindOf(Prop.height) != ValueKind.length) return null;
    final percent = style.percentOf(Prop.height);
    if (percent != 0 && containingHeight == null) return null;
    final specified = style.lengthOf(Prop.height, containingHeight ?? 0);
    final content = switch (borderBox) {
      true => specified - extraHeight,
      false => specified,
    };
    return math.max(0.0, content);
  }

  double _clampHeight(
    ComputedStyle style,
    double contentHeight,
    double? containingHeight,
    double extraHeight,
    bool borderBox,
  ) {
    var result = contentHeight;
    final (minimum, maximum) = _heightRange(
      style,
      containingHeight,
      extraHeight,
      borderBox,
    );
    if (maximum != null) result = math.min(result, maximum);
    if (minimum != null) result = math.max(result, minimum);
    return math.max(0.0, result);
  }

  /// The content heights `min-height` and `max-height` allow, each `null`
  /// when it does not apply.
  /// The border-box [width] of a replaced box whose width is auto, kept
  /// within the widths its min-height and max-height give it through its
  /// ratio, as CSS 2.1 sizes one (section 10.4): a 32 by 32 picture with
  /// max-height 20px is 20 by 20, not 32 wide. A [definiteHeight] gives the
  /// width as it stands within them.
  double _ratioClamped(
    ComputedStyle style,
    ReplacedBox replaced,
    double width,
    double extraWidth,
    double? definiteHeight,
    double? containingHeight,
    double extraHeight,
    bool borderBox,
  ) {
    final keepsRatio =
        replaced.ratio &&
        replaced.width > 0 &&
        replaced.height > 0 &&
        style.isAuto(Prop.width);
    if (!keepsRatio) return width;
    final (minimum, maximum) = _heightRange(
      style,
      containingHeight,
      extraHeight,
      borderBox,
    );
    final perHeight = replaced.width / replaced.height;
    // An `aspect-ratio` of the border box gives the border box its width
    // from the border box's height, padding and borders included.
    final borderRatio = switch (ratioSizesBorderBox(style)) {
      true => aspectRatio(style),
      false => null,
    };
    double across(double contentHeight) => switch (borderRatio) {
      final ratio? => math.max(
        0.0,
        (contentHeight + extraHeight) * ratio - extraWidth,
      ),
      null => contentHeight * perHeight,
    };
    var content = switch (definiteHeight) {
      final height? => across(height),
      null => width - extraWidth,
    };
    if (maximum != null) {
      content = math.min(content, across(math.max(0.0, maximum)));
    }
    if (minimum != null) content = math.max(content, across(minimum));
    return content + extraWidth;
  }

  (double?, double?) _heightRange(
    ComputedStyle style,
    double? containingHeight,
    double extraHeight,
    bool borderBox,
  ) {
    double? resolve(int prop) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      if (style.percentOf(prop) != 0 && containingHeight == null) return null;
      final value = style.lengthOf(prop, containingHeight ?? 0);
      return switch (borderBox) {
        true => value - extraHeight,
        false => value,
      };
    }

    return (resolve(Prop.minHeight), resolve(Prop.maxHeight));
  }

  /// The height an atomic inline of [style] in [block] takes its percentage
  /// height from: the block's content height when that does not depend on
  /// what it holds, `null` otherwise or when no percentage asks for it, so a
  /// box without one keeps its layout from one pass to the next.
  double? atomicContainingHeight(int block, ComputedStyle style) {
    final asks =
        _isPercentage(style, Prop.height) ||
        _isPercentage(style, Prop.minHeight) ||
        _isPercentage(style, Prop.maxHeight);
    if (!asks) return null;
    final height = engine.store.contentHeight[block];
    if (height.isNaN) return null;
    return height;
  }

  /// Whether a relatively positioned box is moved by a share of its
  /// containing block's height.
  static bool _offsetByHeight(ComputedStyle style) =>
      style.position == Kw.relative &&
      (_isPercentage(style, Prop.top) || _isPercentage(style, Prop.bottom));

  static bool _isPercentage(ComputedStyle style, int prop) =>
      style.kindOf(prop) == ValueKind.length && style.percentOf(prop) != 0;

  void _applyRelativeOffset(
    int node,
    ComputedStyle style,
    double containingWidth,
    double? containingHeight,
  ) {
    final store = engine.store;
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    if (style.position != Kw.relative) return;
    double? edge(int prop, double basis) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      return style.lengthOf(prop, basis);
    }

    // Against a height that depends on content a percentage is auto.
    double? vertical(int prop) {
      if (containingHeight == null && _isPercentage(style, prop)) return null;
      return edge(prop, containingHeight ?? 0);
    }

    final left = edge(Prop.left, containingWidth);
    final right = edge(Prop.right, containingWidth);
    final top = vertical(Prop.top);
    final bottom = vertical(Prop.bottom);
    store.offsetX[node] = left ?? -(right ?? 0);
    store.offsetY[node] = top ?? -(bottom ?? 0);
  }

  /// Boxes given a height their content does not resolve percentages
  /// against: table cells sized by their rows, unless the cell or its table
  /// has a height of its own, as in Chrome.
  final Set<int> heightWithoutPercents = {};

  /// Lays out the rows and cells from [index] in [children], the block
  /// flow of [node], in the anonymous table CSS wraps around them, the white
  /// space between them dropped, and returns the index past them. [top]
  /// settles the margins above the table and answers where it starts;
  /// [advance] takes its height.
  int _layoutLooseParts(
    int node,
    List<int> children,
    int index,
    double contentWidth,
    double left,
    double Function() top,
    void Function(double) advance,
    List<int> paintList, {
    ({
      FloatContext floats,
      double minX,
      double maxX,
      double Function() bandTop,
    })?
    beside,
  }) {
    final parts = <int>[];
    var at = index;
    while (at < children.length) {
      final next = children[at];
      if (engine.table.isLoosePart(next)) {
        parts.add(next);
        at++;
        continue;
      }
      final between =
          engine.classify(next) == FlowKind.skip ||
          engine.isCollapsibleBlank(next);
      if (!between) break;
      at++;
    }
    // The anonymous table around loose cells forms a context of its own:
    // it keeps beside the floats it meets, lower down where it does not fit
    // beside them, as a table does.
    var room = contentWidth;
    var shiftX = 0.0;
    var drop = 0.0;
    if (beside case (:final floats, :final minX, :final maxX, :final bandTop)) {
      final least = engine.table.looseMinWidth(node, parts);
      final start = bandTop();
      var at = start;
      for (var step = 0; step < _floatSteps; step++) {
        final (from, to) = floats.span(at, 1, minX, maxX);
        room = math.max(0.0, to - from);
        shiftX = from - minX;
        if (room >= least) break;
        final below = floats.nextBottomBelow(at);
        if (below == null) break;
        at = below;
      }
      drop = at - start;
    }
    final height = engine.table.layoutLoose(
      node,
      parts,
      room,
      left + shiftX,
      top() + drop,
    );
    advance(height + drop);
    paintList.addAll(parts);
    return at;
  }

  /// How many float edges a box looks past for room.
  static const int _floatSteps = 64;

  /// The room a box [node] with a formatting context of its own, [box] its
  /// metrics, gets beside the [floats] that reach the band at [top], as
  /// Chrome gives it: the width it is laid out against, the border-box width
  /// it is given when it fills the room, how far it moves right of where
  /// its margin puts it, and whether it is placed in the room only once laid
  /// out ([_shiftIntoRoom]).
  (double, double?, double, bool) _roomBeside(
    FloatContext floats,
    int node,
    ComputedStyle style,
    BoxMetrics box,
    double top,
    double minX,
    double maxX, {
    required bool ltr,
  }) {
    final contentWidth = maxX - minX;
    final (left, right) = floats.span(top, 1, minX, maxX);
    if (right - left >= contentWidth) return (contentWidth, null, 0, false);
    final display = style.display;
    final noAutoMargin = !box.autoMarginLeft && !box.autoMarginRight;
    // A replaced box with a width of its own takes it, as a box given a
    // width does, and never fills the room.
    final naturalWidth =
        engine.measureReplaced(node, style) != null &&
        !engine.intrinsic.fillsContainer(node, style) &&
        !engine.isBrokenBlockPicture(node, style);
    // A box that fills its line keeps its margins, which may reach over the
    // floats, and percentages of the block's width: only its border box
    // keeps clear of them.
    final fills =
        !naturalWidth &&
        (display == Kw.block ||
            display == Kw.flex ||
            display == Kw.grid ||
            display == Kw.flowRoot ||
            display == Kw.listItem) &&
        style.isAuto(Prop.width) &&
        !_fitsContent(node) &&
        noAutoMargin &&
        style.isAuto(Prop.minWidth) &&
        style.isNone(Prop.maxWidth);
    final startRoom = math.max(box.marginLeft, left - minX);
    if (fills) {
      final endRoom = math.max(box.marginRight, maxX - right);
      return (
        contentWidth,
        math.max(0.0, contentWidth - startRoom - endRoom),
        startRoom - box.marginLeft,
        false,
      );
    }
    // A width of its own, and its percentages, resolve against the
    // containing block; its border box stands by the floats unless its
    // margin reaches past them.
    final ownWidth =
        naturalWidth || style.kindOf(Prop.width) == ValueKind.length;
    if (ltr && noAutoMargin && ownWidth) {
      return (contentWidth, null, startRoom - box.marginLeft, false);
    }
    // With an auto margin too, its auto margins share the room once its
    // width is known.
    if (ownWidth && !noAutoMargin) return (contentWidth, null, 0, true);
    return (math.max(0.0, right - left), null, left - minX, false);
  }

  /// How far the box [node], laid out against the containing block, moves
  /// right of where its own margins put it to stand in the room beside the
  /// [floats] at [top], as Chrome places a box with an auto margin there: a
  /// margin set on a side counts only where it reaches past the floats on
  /// that side, and the auto margins share what the room leaves.
  double _shiftIntoRoom(
    FloatContext floats,
    int node,
    BoxMetrics box,
    double top,
    double minX,
    double maxX,
  ) {
    final (left, right) = floats.span(top, 1, minX, maxX);
    final start = switch (box.autoMarginLeft) {
      true => 0.0,
      false => math.max(0.0, box.marginLeft - (left - minX)),
    };
    final end = switch (box.autoMarginRight) {
      true => 0.0,
      false => math.max(0.0, box.marginRight - (maxX - right)),
    };
    final free = math.max(
      0.0,
      right - left - engine.width(node) - start - end,
    );
    final before = switch ((box.autoMarginLeft, box.autoMarginRight)) {
      (true, true) => free / 2,
      (true, false) => free,
      _ => 0.0,
    };
    return left - minX + start + before - engine.store.marginLeft[node];
  }

  /// [spanWidth], for a multi-column container, is the width a child that
  /// spans its columns is laid out at.
  _FlowResult _flow(
    int node,
    double contentWidth,
    BoxMetrics metrics,
    bool collapseTop,
    bool collapseBottom,
    double? definiteHeight, {
    double? spanWidth,
    int legend = DocumentArena.noNode,
  }) {
    final store = engine.store;
    final floats = engine.floats;
    final originX = engine.floatX;
    final originY = engine.floatY;
    final blockStyle = engine.style(node);
    final deferral = engine.deferral;
    final ownTop = deferral.flowY;
    final split = <int>[];
    final children = engine.flowChildren(node, split: true, splitInto: split);
    // A fieldset's legend stands in its border, out of the flow.
    if (legend != DocumentArena.noNode) children.remove(legend);
    final runs = <InlineRun>[];
    final paintList = <int>[];
    final floating = <int>[];
    final floatItems = <int>[];
    var cursor = 0.0;
    var positive = 0.0;
    var negative = 0.0;
    var atTop = true;
    var topEscape = 0.0;
    var topEscapeNegative = 0.0;
    var baseline = double.nan;
    var lastBaseline = double.nan;
    var takenNegative = 0.0;
    // A box cut by `-webkit-line-clamp` counts the lines of its runs and of
    // the blocks in its flow, and ends after the last it shows, as Chrome
    // cuts it; what follows is laid out and overflows.
    final clampLeftOutside = engine.clampLeft;
    if (blockStyle.lineClamp > 0) engine.clampLeft = blockStyle.lineClamp;
    double? clampedAt;
    var clampedBaseline = double.nan;

    // A child's margin arrives as its sum and its negative part, so what
    // collapses with its neighbours is the largest positive and the most
    // negative of them all.
    void addMargin(double sum, double negativePart) {
      positive = math.max(positive, sum - negativePart);
      negative = math.min(negative, negativePart);
    }

    // Whether the margins waiting hold the top margin of an empty box with
    // clearance, which never collapses with the block's bottom margin.
    var clearedThrough = false;

    double takeMargin() {
      final gap = positive + negative;
      takenNegative = negative;
      positive = 0;
      negative = 0;
      clearedThrough = false;
      return gap;
    }

    void advanceBeforeContent() {
      final gap = takeMargin();
      final escapes = atTop && collapseTop;
      if (escapes) {
        topEscape = gap;
        topEscapeNegative = takenNegative;
      }
      if (!escapes) cursor += gap;
      atTop = false;
    }

    // Where the next in-flow content would start, in the float context's
    // coordinates, with the margins now waiting to be applied.
    double bandTop([double extraMargin = 0]) {
      final p = math.max(positive, extraMargin);
      final n = math.min(negative, extraMargin);
      final gap = switch (atTop && collapseTop) {
        true => 0.0,
        false => p + n,
      };
      return originY + metrics.contentTop + cursor + gap;
    }

    final minX = originX + metrics.contentLeft;
    final maxX = minX + contentWidth;

    void placeFloat(int child, {double? at}) {
      final context = floats;
      if (context == null) {
        // The float was first styled under this pass, after the boxes it
        // floats in were entered without a float context: the pass runs
        // again for them.
        engine.floatsMissed.add(node);
        return;
      }
      final clampState = engine.clampLeft;
      engine.clampLeft = 0;
      layout(child, contentWidth, shrinkToFit: true, bfcRoot: true);
      engine.clampLeft = clampState;
      engine.floatX = originX;
      engine.floatY = originY;
      final style = engine.style(child);
      final marginLeft = store.marginLeft[child];
      final marginTop = store.marginTop[child];
      final outerWidth =
          engine.width(child) + marginLeft + store.marginRight[child];
      final outerHeight =
          engine.height(child) + marginTop + store.marginBottom[child];
      var top = at ?? bandTop();
      final clear = style.clearSide;
      if (clear != Kw.none) top = math.max(top, context.clearBottom(clear));
      final isLeft = style.floatSide == Kw.left;
      final (x, y) = context.place(
        top: top,
        width: outerWidth,
        height: outerHeight,
        isLeft: isLeft,
        minX: minX,
        maxX: maxX,
      );
      context.add(
        left: x,
        top: y,
        right: x + outerWidth,
        bottom: y + outerHeight,
        isLeft: isLeft,
      );
      engine.setPosition(
        child,
        x - originX + marginLeft,
        y - originY + marginTop,
      );
      floatItems.add(child);
    }

    // The width of the margin box of the float [child], laid out as
    // [placeFloat] lays it out.
    double floatOuterWidth(int child) {
      final clampState = engine.clampLeft;
      engine.clampLeft = 0;
      layout(child, contentWidth, shrinkToFit: true, bfcRoot: true);
      engine.clampLeft = clampState;
      engine.floatX = originX;
      engine.floatY = originY;
      return engine.width(child) +
          store.marginLeft[child] +
          store.marginRight[child];
    }

    var index = 0;
    // The first child past the out-of-flow boxes last looked past.
    var flowAt = -1;
    // Whether a line stands between the last block and what comes next.
    var linedSinceBlock = false;

    // A line holding only the edges of [inlines] split around a block.
    void addEdgeLine(List<int> inlines) {
      if (inlines.isEmpty) return;
      final line = SplitEdgeLines.lineOf(engine, node, inlines);
      advanceBeforeContent();
      if (baseline.isNaN) baseline = cursor + line.baseline;
      lastBaseline = cursor + line.baseline;
      cursor += line.height;
    }

    // Whether text follows the block at [at] before the next block.
    bool textFollows(int at) {
      for (var next = at; next < children.length; next++) {
        final child = children[next];
        switch (engine.classify(child)) {
          case FlowKind.block:
            return false;
          case FlowKind.inline when !engine.isCollapsibleBlank(child):
            return true;
          default:
            continue;
        }
      }
      return false;
    }

    // How far an outside marker taller than the text has moved down the
    // line that gives the item its first baseline, with the floats and the
    // boxes out of flow met with it; whether that is still to be decided.
    var markerLead = 0.0;
    var leadPending = blockStyle.display == Kw.listItem;
    // An inside marker with no text before the item's first block, or in
    // an item that holds none, stands on a line of its own above it, as tall
    // as a line of the item's text or the marker, as Chrome sets it.
    if (blockStyle.display == Kw.listItem && _blockComesFirst(children)) {
      if (_marker(node, blockStyle) case (
        :final ascent,
        :final descent,
        inside: true,
      )) {
        final text = engine.text.freshBoxes.box(blockStyle);
        final above = math.max(text.ascent, ascent);
        advanceBeforeContent();
        baseline = cursor + above;
        lastBaseline = baseline;
        cursor += above + math.max(text.descent, descent);
      }
    }
    while (index < children.length) {
      final child = children[index];
      final kind = engine.classify(child);
      if (kind == FlowKind.skip) {
        index++;
        continue;
      }
      if (leadPending && baseline.isNaN && kind != FlowKind.block) {
        leadPending = false;
        markerLead = _markerLead(node, blockStyle);
        cursor += markerLead;
      }
      // A block gives the marker its line by moving down itself.
      if (kind == FlowKind.block && baseline.isNaN && markerLead > 0) {
        cursor -= markerLead;
        markerLead = 0;
        leadPending = true;
      }
      if (kind == FlowKind.outOfFlow && index > flowAt) {
        flowAt = engine.pastOutOfFlow(children, index);
      }
      final startsRun =
          kind == FlowKind.outOfFlow &&
          flowAt < children.length &&
          engine.classify(children[flowAt]) == FlowKind.inline;
      if (kind == FlowKind.outOfFlow && !startsRun) {
        // One that was inline stands where the empty line it would be on
        // puts it, by the block's text-align.
        store.staticX[child] =
            metrics.contentLeft +
            switch (_wasInline(engine.style(child))) {
              true => _emptyLineOffset(blockStyle, contentWidth),
              false => 0.0,
            };
        store.staticLine[child] = 0;
        store.staticY[child] =
            metrics.contentTop + cursor + positive + negative;
        engine.deferral.placedStatic(child);
        floating.add(child);
        index++;
        continue;
      }
      if (kind == FlowKind.floated) {
        placeFloat(child);
        index++;
        continue;
      }
      if (kind == FlowKind.inline || startsRun) {
        final items = <int>[];
        var hasContent = false;
        // Floats after the last text of the stretch: they belong on its last
        // line, or below it when that line has no room for them.
        final trailing = <int>[];
        // A `<br>` with `clear` that ends the stretch moves what follows it
        // below the floats.
        var clearAfter = Kw.none;
        // Floats between the items after the first text, each with the item
        // it stands before: they are placed with the line they stand on.
        final anchored = <(int, int)>[];
        // Whether the last content of the stretch ends in a forced break:
        // the floats after it stand on the line the break starts, below
        // the run's lines.
        var endsInBreak = false;
        while (index < children.length) {
          final next = children[index];
          final nextKind = engine.classify(next);
          if (nextKind == FlowKind.block) break;
          if (nextKind == FlowKind.outOfFlow) {
            store.staticX[next] = metrics.contentLeft;
            store.staticLine[next] = 0;
            store.staticY[next] =
                metrics.contentTop + cursor + positive + negative;
            engine.deferral.placedStatic(next);
            floating.add(next);
            // The run notes where on its lines the box stands.
            items.add(next);
            index++;
            continue;
          }
          if (nextKind == FlowKind.floated) {
            // A float after a `<br>` that clears starts below the floats it
            // clears, with what follows it, as in Chrome.
            if (clearAfter != Kw.none) break;
            switch (hasContent) {
              case true:
                trailing.add(next);
              case false:
                placeFloat(next);
            }
            index++;
            continue;
          }
          if (nextKind == FlowKind.inline) {
            items.add(next);
            if (!engine.isCollapsibleBlank(next)) {
              hasContent = true;
              clearAfter = switch (engine.arena.tagAtom[next] == Atoms.br) {
                true => engine.style(next).clearSide,
                false => Kw.none,
              };
              endsInBreak = _endsInBreak(next);
              // Text follows them, so they stand on the line they were met
              // on.
              for (final waiting in trailing) {
                anchored.add((waiting, items.length - 1));
              }
              trailing.clear();
            }
          }
          index++;
        }
        if (!hasContent) {
          // An absolutely positioned box that was inline stands where an
          // empty line would put it: at the side or the middle the block's
          // text-align takes, as Chrome places it with no line to stand on.
          final aligned = _emptyLineOffset(blockStyle, contentWidth);
          if (aligned != 0) {
            for (final item in items) {
              if (engine.classify(item) != FlowKind.outOfFlow) continue;
              if (!_wasInline(engine.style(item))) continue;
              store.staticX[item] = metrics.contentLeft + aligned;
            }
          }
          continue;
        }
        final clamp = math.max(engine.clampLeft, 0);
        // Boxes in the run lay out their own lines unclamped.
        final clampState = engine.clampLeft;
        engine.clampLeft = 0;
        final startTop = bandTop();
        final isFirstRun = runs.isEmpty && paintList.isEmpty;
        final markerRoom = switch (blockStyle.display == Kw.listItem) {
          true => ListMarker.insideRoomOf(engine, node, blockStyle),
          false => 0.0,
        };
        // A marker taller than the text makes the first line taller.
        final marker = switch (isFirstRun &&
            blockStyle.display == Kw.listItem) {
          true => _markerBox(node, blockStyle),
          false => null,
        };
        final indents = LineIndents.of(
          blockStyle,
          contentWidth,
          firstRun: isFirstRun,
          markerRoom: markerRoom,
        );
        final indent = indents.first;
        final breakIndent = indents.afterBreak;
        final lineWidth = contentWidth - indents.shift;
        // Atomic boxes of the run far below the view may be estimated.
        deferral.flowY = ownTop + metrics.contentTop + cursor;
        if (floats == null) {
          for (final (waiting, _) in anchored) {
            placeFloat(waiting);
          }
          anchored.clear();
        }
        final clearOfFloats =
            (floats == null || floats.isEmpty) && anchored.isEmpty;
        // Floats that reach below the run's top stand beside some of its
        // lines, each laid out in the room they leave at its height.
        final beside = switch (floats) {
          final context?
              when context.bottom > startTop || anchored.isNotEmpty =>
            FloatRoom(
              floats: context,
              top: startTop,
              minX: minX,
              width: contentWidth,
              indentShift: indents.shift,
              lineHeight: engine.fontHeight(blockStyle),
              anchored: anchored,
              place: (child, at) => placeFloat(child, at: at),
              outerWidth: floatOuterWidth,
            ),
          _ => null,
        };
        var run = switch (clearOfFloats && clamp == 0) {
          true => _keptRun(
            node,
            items,
            lineWidth,
            indent,
            breakIndent,
            marker,
          ),
          false => null,
        };
        // A run whose lines all have the room its first has is laid out that
        // narrow, as text clear of floats is, without its lines planned one
        // by one: a paragraph beside a tall figure. A float that starts or
        // ends within the first line's height leaves its lines different
        // rooms however tall the run is, so that layout is not tried:
        // paulgraham.com's index sets a 14px bullet beside each title and
        // laid out its 235 titles twice.
        var uniformOffset = double.nan;
        if (beside != null &&
            anchored.isEmpty &&
            !_clearsInside(items) &&
            beside.floats.steadyBetween(
              startTop,
              startTop + beside.lineHeight,
            )) {
          final height = beside.lineHeight;
          final (left, right) = beside.floats.span(
            startTop,
            height,
            minX,
            maxX,
          );
          final room = math.max(right - left - indents.shift, 0.0);
          final narrow = engine.inline.layoutRun(
            node,
            items,
            clampLines: clamp,
            room,
            indent: indent,
            breakIndent: breakIndent,
            marker: marker,
          );
          if (narrow != null) {
            final same =
                beside.floats.steadyBetween(
                  startTop,
                  startTop + math.max(narrow.height, height),
                ) &&
                narrow.layoutWidth + narrow.boxOverflow <=
                    room + _overflowSlack;
            if (same) {
              run = narrow;
              uniformOffset = left - minX;
            }
            if (!same) engine.inline.forget(narrow);
          }
        }
        run ??= engine.inline.layoutRun(
          node,
          items,
          clampLines: clamp,
          lineWidth,
          indent: indent,
          breakIndent: breakIndent,
          marker: marker,
          previous: switch (clearOfFloats && clamp == 0) {
            true => _previousRun(node, items, lineWidth),
            false => null,
          },
          beside: switch (uniformOffset.isNaN) {
            true => beside,
            false => null,
          },
        );
        deferral.flowY = ownTop;
        // Floats on lines the plan did not reach stand where they were met.
        for (final (waiting, _) in anchored) {
          if (beside?.placed.contains(waiting) ?? false) continue;
          placeFloat(waiting);
        }
        var runOffset = switch (uniformOffset.isNaN) {
          true => 0.0,
          false => uniformOffset,
        };
        var shift = 0.0;
        final context = floats;
        final unplanned =
            beside != null && uniformOffset.isNaN && run?.floatPlan == null;
        if (run != null && context != null && unplanned) {
          // Lines that could not be planned one by one are all as short as
          // the first; a line with no room for even one word moves below
          // the float.
          var top = startTop;
          var guard = 0;
          while (true) {
            final (left, right) = context.span(
              top,
              engine.fontHeight(blockStyle),
              minX,
              maxX,
            );
            final available = right - left;
            runOffset = left - minX;
            final current = run;
            if (current == null) break;
            if (available >= contentWidth) {
              if (guard > 0) {
                engine.inline.forget(current);
                run = engine.inline.layoutRun(
                  node,
                  items,
                  clampLines: clamp,
                  lineWidth,
                  indent: indent,
                  breakIndent: breakIndent,
                  marker: marker,
                );
              }
              break;
            }
            engine.inline.forget(current);
            run = engine.inline.layoutRun(
              node,
              items,
              math.max(available - indents.shift, 0),
              clampLines: clamp,
              indent: indent,
              breakIndent: breakIndent,
              marker: marker,
            );
            final narrow = run;
            if (narrow == null) break;
            final overflows =
                narrow.layoutWidth + narrow.boxOverflow >
                available - indents.shift + 0.5;
            final next = switch (overflows) {
              true => context.nextBottomBelow(top),
              false => null,
            };
            if (next == null || guard++ > 8) break;
            top = next;
          }
          shift = top - startTop;
        }
        engine.clampLeft = clampState;
        if (run == null) {
          // Nothing took a line, so the floats stand where they were met,
          // and the boxes out of flow inside its inline boxes where an
          // empty line would put them, drawn with the block's own.
          for (final waiting in trailing) {
            placeFloat(waiting);
          }
          for (final inner in _outOfFlowInside(items)) {
            store.staticX[inner] = metrics.contentLeft;
            store.staticLine[inner] = 0;
            store.staticY[inner] =
                metrics.contentTop + cursor + positive + negative;
            engine.deferral.placedStatic(inner);
            floating.add(inner);
          }
          continue;
        }
        // The marker moves the line down only as far as it reaches past
        // the line's own height above its baseline.
        if (markerLead > 0 && baseline.isNaN) {
          final strut = engine.text.freshBoxes.box(blockStyle).ascent;
          final taller = run.baseline - strut;
          if (taller > 0) cursor -= math.min(markerLead, taller);
          markerLead = 0;
        }
        if (clearOfFloats && blockStyle.balancesLines) {
          run = _balanced(node, items, run, lineWidth, indent, breakIndent);
          runOffset = _balancedOffset(run, blockStyle, lineWidth);
        }
        advanceBeforeContent();
        cursor += shift;
        run.x =
            metrics.contentLeft +
            runOffset +
            indents.leftOf(blockStyle) -
            run.glyphShift -
            _rtlOverflow(run, blockStyle);
        run.y = metrics.contentTop + cursor;
        engine.inline.placeRun(run);
        if (baseline.isNaN) baseline = cursor + run.baseline;
        if (run.height > 0) lastBaseline = cursor + run.lastBaseline;
        cursor += run.height;
        if (clamp == 0 && engine.clampLeft < 0) _endInEllipsis();
        if (clamp > 0) {
          engine.clampLeft -= run.clampedLines;
          if (engine.clampLeft <= 0) {
            engine.clampLeft = -1;
            clampedAt = cursor;
            clampedBaseline = lastBaseline;
            if (!run.clampCut) engine.clampTail = run;
          }
        }
        paintList.add(-1 - runs.length);
        runs.add(run);
        if (run.height > 0) linedSinceBlock = true;
        // A run of nothing but empty inline boxes takes no room, so the
        // floats after it stand where they were met.
        final empty = run.height <= 0;
        for (final waiting in switch (empty) {
          true => trailing,
          false => const <int>[],
        }) {
          placeFloat(waiting);
        }
        if (trailing.isNotEmpty && !empty) {
          _placeTrailing(
            run,
            trailing,
            originY,
            placeFloat,
            beside: beside,
            afterBreak: endsInBreak,
          );
        }
        if (floats case final context? when clearAfter != Kw.none) {
          final below = context.clearBottom(clearAfter) - originY;
          cursor = math.max(cursor, below - metrics.contentTop);
        }
        continue;
      }

      if (engine.table.isLoosePart(child)) {
        final clampState = engine.clampLeft;
        engine.clampLeft = 0;
        index = _layoutLooseParts(
          node,
          children,
          index,
          contentWidth,
          metrics.contentLeft,
          beside: switch (floats) {
            final context? when !context.isEmpty => (
              floats: context,
              minX: minX,
              maxX: maxX,
              bandTop: bandTop,
            ),
            _ => null,
          },
          () {
            advanceBeforeContent();
            return metrics.contentTop + cursor;
          },
          (height) => cursor += height,
          paintList,
        );
        engine.clampLeft = clampState;
        continue;
      }
      if (!linedSinceBlock && split.isNotEmpty) {
        addEdgeLine(
          SplitEdgeLines.edgesAt(engine, child, node, start: true),
        );
      }
      final style = engine.style(child);
      // The lines of a box written the other way run along the block's
      // height, which bounds them when it is definite.
      final childMetricsNeedHeight =
          style.kindOf(Prop.height) == ValueKind.length ||
          _offsetByHeight(style) ||
          (engine.writing.inUse && engine.writing.isRoot(child));
      var childContaining = switch (spanWidth) {
        final across? when MultiColumn.spans(style) => across,
        _ => contentWidth,
      };
      double? fillWidth;
      var shiftX = 0.0;
      var intoRoom = false;
      var clearTo = double.negativeInfinity;
      // Where a box with a formatting context of its own meets floats.
      var besideAt = double.nan;
      BoxMetrics? besideBox;
      if (floats != null) {
        final childBox = BoxMetrics(style, contentWidth, engine.units);
        final estimate = bandTop(
          collapsedTopMargin(engine, child, childBox.marginTop, contentWidth),
        );
        final clear = style.clearSide;
        // Floats the box would stand below anyway give it no clearance, so
        // an empty box that clears none still collapses through.
        if (clear != Kw.none) {
          final below = floats.clearBottom(clear);
          if (below > estimate) clearTo = below;
        }
        final top = math.max(estimate, clearTo);
        final display = style.display;
        // A scroll container starts a formatting context; `overflow: clip`
        // does not, but every block-level replaced box keeps clear of
        // floats whatever its overflow: a form field or a frame as much as
        // a picture.
        final formsContext =
            style.isScrollContainer ||
            _ownsContext(child, style) ||
            BlockContentAlignment.aligns(style) ||
            (display != Kw.block &&
                display != Kw.listItem &&
                display != Kw.inline);
        final keepsClear =
            !floats.isEmpty &&
            (formsContext || engine.measureReplaced(child, style) != null);
        if (keepsClear) {
          besideAt = top;
          besideBox = childBox;
          (childContaining, fillWidth, shiftX, intoRoom) = _roomBeside(
            floats,
            child,
            style,
            childBox,
            top,
            minX,
            maxX,
            ltr: blockStyle.keywordOf(Prop.direction) != Kw.rtl,
          );
        }
        engine.floatX = minX + shiftX + childBox.marginLeft;
        engine.floatY = top;
      }
      deferral.flowY =
          ownTop + metrics.contentTop + cursor + positive + negative;
      deferral.candidate = deferral.active && besideAt.isNaN;
      // Lines inside a box with a formatting context of its own are not
      // counted.
      final clampBefore = engine.clampLeft;
      final countsLines = clampBefore > 0 && _flowsLines(style);
      if (clampBefore > 0 && !countsLines) engine.clampLeft = 0;
      final clampAtLayout = engine.clampLeft;
      final childContainingHeight = switch (childMetricsNeedHeight &&
          !heightWithoutPercents.contains(node)) {
        true => definiteHeight,
        false => null,
      };
      layout(
        child,
        childContaining,
        forcedWidth: fillWidth,
        containingHeight: childContainingHeight,
      );
      // A box that does not fit in the room beside the floats goes down to
      // the first float edge below which it fits, as Chrome places it.
      if ((floats, besideBox) case (final context?, final box?)) {
        var at = besideAt;
        if (intoRoom) {
          shiftX = _shiftIntoRoom(context, child, box, at, minX, maxX);
        }
        for (var step = 0; step < _floatSteps; step++) {
          final (_, right) = context.span(at, 1, minX, maxX);
          final end = shiftX + store.marginLeft[child] + engine.width(child);
          if (end <= right - minX + 0.01) break;
          final below = context.nextBottomBelow(at);
          if (below == null) break;
          at = below;
          (childContaining, fillWidth, shiftX, intoRoom) = _roomBeside(
            context,
            child,
            style,
            box,
            at,
            minX,
            maxX,
            ltr: blockStyle.keywordOf(Prop.direction) != Kw.rtl,
          );
          engine.floatX = minX + shiftX + box.marginLeft;
          engine.floatY = at;
          engine.clampLeft = clampAtLayout;
          layout(
            child,
            childContaining,
            forcedWidth: fillWidth,
            containingHeight: childContainingHeight,
          );
          if (intoRoom) {
            shiftX = _shiftIntoRoom(context, child, box, at, minX, maxX);
          }
        }
        // It stands there as a box with clearance does.
        if (at > besideAt) clearTo = math.max(clearTo, at);
      }
      deferral.candidate = false;
      deferral.flowY = ownTop;
      engine.floatX = originX;
      engine.floatY = originY;
      if (clampBefore > 0 && !countsLines) engine.clampLeft = clampBefore;
      // Any box after it, an empty one too, gives the last line kept its
      // ellipsis.
      if (clampBefore < 0) _endInEllipsis();
      final clampsHere = countsLines && engine.clampLeft < 0;
      index++;
      final marginTop = store.marginTop[child];
      final marginBottom = store.marginBottom[child];
      final negativeTop = store.marginTopNegative[child];
      final negativeBottom = store.marginBottomNegative[child];
      final marginLeft = store.marginLeft[child];
      if (store.collapsesThrough[child] != 0 &&
          clearTo == double.negativeInfinity) {
        // The box stands where its top margin, collapsed with the margins
        // waiting before it, puts it; its bottom margin only moves what
        // follows (CSS 2.1 8.3.1, as Chrome positions it).
        addMargin(marginTop, negativeTop);
        final escapes = atTop && collapseTop;
        final waiting = switch (escapes) {
          true => 0.0,
          false => positive + negative,
        };
        addMargin(marginBottom, negativeBottom);
        engine.setPosition(
          child,
          metrics.contentLeft + shiftX + marginLeft,
          metrics.contentTop + cursor + waiting,
        );
        paintList.add(child);
        continue;
      }
      addMargin(marginTop, negativeTop);
      // Clearance replaces the margin above the box and keeps it from
      // collapsing with the margin of its parent.
      final naturalTop =
          originY + metrics.contentTop + cursor + positive + negative;
      final hasClearance =
          clearTo > double.negativeInfinity && clearTo > naturalTop;
      if (hasClearance) {
        cursor += takeMargin();
        atTop = false;
        cursor = math.max(cursor, clearTo - originY - metrics.contentTop);
      } else {
        advanceBeforeContent();
      }
      final childBaseline = store.baseline[child];
      // An outside marker reaching higher above the first baseline than the
      // block holding it stands below the item's top moves the block down,
      // as Chrome places it.
      if (baseline.isNaN &&
          !childBaseline.isNaN &&
          blockStyle.display == Kw.listItem &&
          _takesMarker(style)) {
        final ascent = _outsideMarkerAscent(node, blockStyle);
        if (ascent > childBaseline) cursor += ascent - childBaseline;
      }
      engine.setPosition(
        child,
        metrics.contentLeft + shiftX + marginLeft,
        metrics.contentTop + cursor,
      );
      if (baseline.isNaN && !childBaseline.isNaN) {
        baseline = cursor + childBaseline;
      }
      // A table is skipped for the last baseline, which an inline block
      // stands on, as Chrome skips it: what came before it stays the last.
      final childLast = store.lastBaseline[child];
      if (!childLast.isNaN && style.display != Kw.table) {
        lastBaseline = cursor + childLast;
      }
      cursor += engine.height(child);
      if (clampsHere && clampedAt == null) {
        clampedAt = cursor;
        clampedBaseline = lastBaseline;
      }
      paintList.add(child);
      addMargin(marginBottom, negativeBottom);
      // The margins after an empty box with clearance collapse with its own
      // and count from where its top margin starts (CSS 2.1 8.3.1, as
      // Chrome lays it out).
      if (hasClearance && store.collapsesThrough[child] != 0) {
        addMargin(marginTop, negativeTop);
        cursor -= marginTop;
        clearedThrough = true;
      }
      linedSinceBlock = false;
      if (split.isNotEmpty && !textFollows(index)) {
        final edges = SplitEdgeLines.edgesAt(engine, child, node, start: false);
        addEdgeLine(edges);
        linedSinceBlock = edges.isNotEmpty;
      }
    }
    if (blockStyle.lineClamp > 0 || clampLeftOutside == 0) {
      engine.clampLeft = clampLeftOutside;
      engine.clampTail = null;
    }
    if (runs.isNotEmpty) store.runs[node] = runs;
    paintList.addAll(floatItems);
    _recordItems(node, paintList, floating);
    for (final inline in split) {
      _sizeSplit(inline, runs);
    }
    // A block holding only floats collapses through, as in Chrome: its
    // floats stand below the margins met before them, and the margins
    // after it collapse with those.
    final empty = atTop;
    var bottomEscape = 0.0;
    var bottomEscapeNegative = 0.0;
    final collapsesThrough = atTop && collapseTop && collapseBottom;
    if (collapsesThrough) {
      topEscape = takeMargin();
      topEscapeNegative = takenNegative;
    }
    final keepsMargin = !collapseBottom || clearedThrough;
    if (!collapsesThrough && !keepsMargin) {
      bottomEscape = takeMargin();
      bottomEscapeNegative = takenNegative;
    }
    if (!collapsesThrough && keepsMargin) cursor += takeMargin();
    if (clampedAt case final at?) {
      return (
        height: at,
        topEscape: topEscape,
        topEscapeNegative: topEscapeNegative,
        bottomEscape: 0,
        bottomEscapeNegative: 0,
        empty: false,
        baseline: baseline,
        lastBaseline: clampedBaseline,
      );
    }
    return (
      height: cursor,
      topEscape: topEscape,
      topEscapeNegative: topEscapeNegative,
      bottomEscape: bottomEscape,
      bottomEscapeNegative: bottomEscapeNegative,
      empty: empty,
      baseline: baseline,
      lastBaseline: lastBaseline,
    );
  }
}
