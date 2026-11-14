import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/line_plan.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/text_shadows.dart';

/// One paragraph of inline content inside a block: consecutive inline-level
/// children laid out as lines. A block with only block children has none; a
/// block that mixes both has one per inline stretch.
final class InlineRun {
  InlineRun({required this.id, required this.items, required this.block});

  /// Unique key of this run's paragraph in the paragraph pool.
  final int id;

  /// The block container the run belongs to.
  final int block;

  /// The run's top-level children, in order.
  final List<int> items;

  double x = 0;
  double y = 0;
  double width = 0;

  /// The passes that draw the text shadows of the run, first drawn first;
  /// `null` until its paragraph was first drawn.
  List<TextShadowPass>? textShadowPasses;

  /// How far the text engine draws the glyphs to the right of where the
  /// lines start, which the run's [x] is moved back by.
  double glyphShift = 0;

  /// Room left before the first line, for `text-indent` and inside markers,
  /// and whether words that do not fit were broken, so the paragraph can be
  /// built the same way again after the pool dropped it.
  double indent = 0;

  /// Room after each forced break, for `text-indent: each-line`.
  double breakIndent = 0;

  /// How far a list marker reaches about the first line's baseline, past
  /// the text's, kept so the paragraph is built the same way again.
  BoxExtent? marker;
  bool breaksLongWords = false;

  /// The width the paragraph was laid out at: the run's width, or the widest
  /// unbreakable word when that is wider, as CSS overflows rather than breaks
  /// inside a word.
  double layoutWidth = 0;

  /// How far the widest line reaches past [layoutWidth]: a box too wide for
  /// its line overflows it while the paragraph keeps the line's width.
  double boxOverflow = 0;
  double height = 0;

  /// The lines a `-webkit-line-clamp` let the run take, the last cut off
  /// with an ellipsis when more follows, or 0 when it is not clamped.
  int clampLines = 0;

  /// The lines the run took under [clampLines].
  int clampedLines = 0;

  /// Whether [clampLines] cut text of the run off.
  bool clampCut = false;

  /// Whether its last line ends in an ellipsis for what follows it in the
  /// box its line clamp cuts, the run's own text all shown.
  bool ellipsisAfter = false;

  /// Where the last line [clampLines] lets the run take ends as it breaks
  /// unclamped, which the paragraph ends it at, or -1.
  int clampEnd = -1;

  /// The lines the run broke into in Dart, without a native paragraph, or 0
  /// when a paragraph was shaped for it. The paragraph built to draw it is
  /// checked against this.
  int plainLines = 0;

  /// Distance from the run's top to the first baseline, and to the last.
  double baseline = 0;
  double lastBaseline = 0;

  /// Text nodes with their code-unit range in the paragraph.
  final List<InlineSpan> spans = [];

  /// Inline elements with the range their content covers.
  final List<InlineBoxRange> boxes = [];

  /// Where the paragraph holds the margin, border and padding of inline
  /// boxes, which is room and no text, in order.
  final List<int> edges = [];

  /// Inline boxes split over lines whose edges the paragraph sets by the way
  /// the box reads, as the builder's isolated edges, so a paragraph built
  /// again to draw the run says the same.
  Set<int> isolatedEdges = const {};

  /// The inline elements the paragraph sets apart in boxes to align them
  /// with their line, so one built again to draw the run sets apart the
  /// same: whether one fits its line is not asked again at another width.
  Set<int> alignedApart = const {};

  /// Where lines start inside boxes under `box-decoration-break: clone`,
  /// which the paragraph writes their edges around, so one built again to
  /// draw the run says the same.
  Set<int> cloneBreaks = const {};

  /// The boxes under `box-decoration-break: clone` whose edges the
  /// paragraph writes on every line a piece of them stands on.
  Set<int> clonedBoxes = const {};

  /// Where its lines stand beside floats, so the paragraph is built the
  /// same way again; `null` for a run clear of floats, and for one whose
  /// lines beside floats could not be planned, laid out narrower as a
  /// whole.
  LinePlan? floatPlan;

  /// How each line moves to the column a multi-column container put it
  /// in, two numbers a line as [LinePlan.perLine] has them (across, and
  /// down from the line before), so the paragraph is built the same way
  /// again; `null` for a run whose lines stand together.
  Float64List? columnPlan;

  /// How far above [y] its highest line stands, 0 or less: a line a
  /// multi-column container moved to the top of a column may stand above
  /// where the paragraph starts. Painting and hit testing reach it from
  /// there to [y] plus [height].
  double extentTop = 0;

  /// Whether the run was built beside floats, with the places its text may
  /// wrap without a space marked (see `WrapMarks`), so it is built the same
  /// way again.
  bool wrapMarks = false;

  /// Out-of-flow boxes met in the run's text, in order, and where each would
  /// stand on its line: the left or right edge it starts at, and the top,
  /// inside the run.
  final List<int> outOfFlow = [];
  final List<double> outOfFlowOffsets = [];

  /// For each of [outOfFlow], whether the line reads from the right where
  /// it was met, so its offset is the box's right edge.
  final List<bool> outOfFlowReadsRight = [];

  /// Atomic inline boxes (inline-block, replaced) in placeholder order.
  final List<int> atomics = [];

  /// Where in the paragraph each atomic box stands, by node, for the
  /// pieces of an inline split around a block that hold boxes alone.
  Map<int, int> atomicAt = const {};

  /// Left and top of each atomic box's margin box inside the run.
  final List<double> atomicOffsets = [];

  /// Broken images whose `alt` text the run shows, with the left, top,
  /// width and height of their icon and text inside the run (taller than
  /// the text when the image has padding).
  final List<int> brokenImages = [];
  final List<double> brokenOffsets = [];

  /// Atomic boxes far below the part of the page laid out, left out of the
  /// paragraph and estimated: one placeholder stands for them all, and
  /// they are placed at its top, [tailTop] inside the run.
  final List<int> tailNodes = [];
  double tailTop = 0;

  /// The top of each line of the paragraph, kept for a run of many atomic
  /// boxes so the next layout of it can start where a line starts.
  List<double> lineTops = const [];

  /// Whether the run holds nothing but atomic boxes and collapsible spaces
  /// between them, so its lines can be cut between items.
  bool plainAtomics = false;

  /// Leading [items] the paragraph leaves out: the lines they filled when
  /// the run was laid out before, far above the part of the page laid out
  /// now, are one placeholder [headHeight] tall, and their boxes keep their
  /// places.
  int headItems = 0;
  double headHeight = 0;

  /// What the line of the head placeholder adds to its height, the text's
  /// leading, so the next run can size its placeholder to the line it
  /// stands for.
  double headSlack = 0;

  /// Whether the run was broken narrower than [width] to even out its
  /// lines, for `text-wrap: balance`; [layoutWidth] is then that width.
  bool balanced = false;

  /// Whether the run's `text-wrap: balance` lines were broken as Chrome
  /// scores them, at the run's own width.
  bool scoreBalanced = false;

  /// The widths, exclusive, between which the run breaks into the same
  /// lines; a run whose breaks are not known holds only at its own width.
  double keepsAbove = double.infinity;
  double keepsBelow = double.negativeInfinity;

  /// The block's style, the store's epoch and the fonts' version the run
  /// was laid out with, which a later layout may keep it under.
  ComputedStyle? blockStyle;
  int epoch = 0;
  int fontVersion = 0;
}

/// A text node's slice of a paragraph.
final class InlineSpan {
  const InlineSpan(
    this.node,
    this.start,
    this.end, {
    this.text = '',
    this.rooms = const [],
    this.joinedAfter = false,
  });

  final int node;
  final int start;
  final int end;

  /// Whether a zero-width joiner the paragraph holds right after [end]
  /// keeps the span's last letter joined to the text after it: the text
  /// engine shapes the two as one cluster, which the span's boxes take in.
  final bool joinedAfter;

  /// What the paragraph holds for this span, whitespace collapsed, for text
  /// search. Empty when the span's text is not kept.
  final String text;

  /// Where, counted from [start] and in order, the paragraph holds edges of
  /// cloned boxes inside the node's text, which are none of its own.
  final List<int> rooms;

  /// The offset into the node's text as shown of the paragraph's [offset].
  int shownAt(int offset) {
    final within = offset - start;
    var taken = 0;
    for (final room in rooms) {
      if (room >= within) break;
      taken++;
    }
    return within - taken;
  }

  /// The paragraph's offset of [shown], an offset into the node's text as
  /// shown: after the edges there, or before them for the [end] of a
  /// stretch.
  int paragraphAt(int shown, {bool end = false}) {
    var within = shown;
    for (final room in rooms) {
      final passed = switch (end) {
        true => room < within,
        false => room <= within,
      };
      if (!passed) break;
      within++;
    }
    return start + within;
  }
}

/// An inline element's slice of a paragraph, for backgrounds and hit tests.
final class InlineBoxRange {
  const InlineBoxRange(this.node, this.start, this.end);

  final int node;
  final int start;
  final int end;
}

/// The tracks of a grid container as laid out: their sizes in pixels, in
/// both directions, and the names of the lines between them, which
/// `getComputedStyle` writes as the resolved value of
/// `grid-template-columns` and `grid-template-rows`.
final class GridTracks {
  const GridTracks({
    required this.columns,
    required this.rows,
    required this.columnNames,
    required this.rowNames,
    this.columnPositions = const [],
    this.rowPositions = const [],
    this.explicitColumns = 0,
    this.explicitRows = 0,
    this.columnShift = 0,
    this.rowShift = 0,
  });

  final List<double> columns;
  final List<double> rows;

  /// For each line, the names it has: one more entry than there are tracks,
  /// or fewer when the lines past the template have none.
  final List<List<String>> columnNames;
  final List<List<String>> rowNames;

  /// Where each track starts from the start of the content box, along the
  /// way the axis reads, content distribution included.
  final List<double> columnPositions;
  final List<double> rowPositions;

  /// How many tracks the template gives, which negative line numbers
  /// count back from.
  final int explicitColumns;
  final int explicitRows;

  /// How many implicit tracks come before the explicit grid, placed there
  /// by lines that reach before its first line.
  final int columnShift;
  final int rowShift;
}

/// Per-node layout state that lives beside the arena's geometry lanes.
final class LayoutStore {
  /// How far below the top of its placeholder each `::before` or `::after`
  /// showing a picture stands: the line it stands on in its inline box
  /// reaches that far above the picture (see `InlineBuilder`).
  final Map<int, double> pictureDrops = HashMap();
  LayoutStore([int capacity = 1024]) {
    _allocate(capacity);
  }

  int _capacity = 0;

  /// Margins after collapsing through the box's own edges, which is what its
  /// parent uses to place it.
  late Float32List marginTop;
  late Float32List marginBottom;

  /// The negative part of those margins. Adjoining margins collapse to the
  /// largest positive one plus the most negative one, so a margin that
  /// escaped a box has to keep its two parts apart.
  late Float32List marginTopNegative;
  late Float32List marginBottomNegative;
  late Float32List marginLeft;
  late Float32List marginRight;

  /// Distance from the border box top to the first line's baseline, or NaN.
  late Float32List baseline;

  /// Distance from the border box top to the last line's baseline in flow,
  /// or NaN, which an inline block stands on.
  late Float32List lastBaseline;

  /// `position: relative` shift, applied at paint and hit-test time only.
  late Float32List offsetX;
  late Float32List offsetY;

  /// The inputs of the last layout, so an unchanged box is not laid out again.
  late Float32List cacheWidth;
  late Float32List cacheForcedWidth;
  late Float32List cacheForcedHeight;
  late Float32List cacheContainingHeight;
  late Uint8List cacheFlags;

  /// The height a block's content takes whatever it holds, as its last
  /// layout found it, or NaN when its height depends on its content: what
  /// a percentage height of an atomic inline in it resolves against.
  late Float32List contentHeight;

  /// How tall a block's content laid in flow is, before a set height makes
  /// the block taller or shorter, as its last layout found it.
  late Float32List flowHeight;

  /// What a box's layout reads from its own forced height: [heightUnsafe]
  /// when changing it would reflow the content, [heightGrowsOnly] when only
  /// shrinking it would, [heightPercent] when the box itself sizes by a
  /// percentage of a height, [heightPercentBelow] when a descendant does.
  late Uint8List heightFlags;

  /// Whether the box's margins collapsed through it (empty block).
  late Uint8List collapsesThrough;

  /// Intrinsic widths of the border box, valid for [intrinsicStamp].
  late Float32List minContent;
  late Float32List maxContent;
  late Int32List intrinsicStamp;

  /// Set to [epoch] when the widths were measured with nothing dirty below
  /// the box, so they stay good across layout passes.
  late Int32List intrinsicCleanEpoch;

  /// Min-content width from the content alone, ignoring a specified width,
  /// as a flex item's automatic minimum reads it; kept as [minContent] is.
  late Float64List contentMin;
  late Int32List contentMinStamp;
  late Int32List contentMinCleanEpoch;

  /// The content size of a replaced element, and whether the box has one
  /// and keeps its ratio ([replacedNone], [replacedFree] or
  /// [replacedWithRatio]); kept as [minContent] is.
  late Float64List replacedWidth;
  late Float64List replacedHeight;
  late Uint8List replacedKind;
  late Int32List replacedStamp;
  late Int32List replacedCleanEpoch;

  static const int replacedNone = 0;
  static const int replacedFree = 1;
  static const int replacedWithRatio = 2;

  /// Bumped by [invalidateAll], which retires every cross-pass cache.
  int epoch = 1;

  /// Inline runs by block container.
  final Map<int, List<InlineRun>> runs = {};

  /// The floats a block that shares its formatting context put in it, from
  /// its own top left corner (see [FloatContext.copyFrom]), so a layout
  /// that takes the block from the cache puts them in again.
  final Map<int, Float64List> heldFloats = {};

  /// The floats of its formatting context a block that shares it was laid
  /// out beside, from its own top left corner (see
  /// [FloatContext.reachingFrom]): the block is kept when it meets the same
  /// ones again.
  final Map<int, Float64List> reachedFloats = {};

  /// The runs a block had before the layout of it now, whose paragraphs are
  /// gone but whose lines and boxes a new run may start from.
  final Map<int, List<InlineRun>> lastRuns = {};

  /// What a box paints, in order: child node ids, and `-1 - index` for an
  /// entry of [runs]. Only in-flow content, so positions are non-decreasing.
  final Map<int, List<int>> paintItems = {};

  /// Absolutely positioned and fixed children, in tree order.
  final Map<int, List<int>> outOfFlow = {};

  /// The used top, right, bottom and left margins of a flex item that has an
  /// automatic one, which a flex layout shares out among them; the rest of
  /// the boxes read theirs from the lanes above.
  final Map<int, List<double>> autoMargins = {};

  /// The track sizes a grid container used on its last layout.
  final Map<int, GridTracks> gridTracks = {};

  /// How tall the captions above and below a table stand, outside its
  /// border box but inside its box, for the tables that have any.
  final Map<int, (double, double)> captionRoom = {};

  /// For a fieldset with a legend in its top border: how far down its
  /// border and background start, the border drawn through the legend's
  /// middle, and the left and right of the gap the legend leaves in it,
  /// relative to the fieldset's border box; then how far below the border
  /// the legend reaches, the room its content and its absolutely positioned
  /// children start below.
  final Map<int, (double, double, double, double)> legendBands = {};

  /// How far a box's own content reaches past its border box, relative to
  /// its top-left, for culling. Equal to the size when nothing overflows.
  late Float32List overflowRight;
  late Float32List overflowBottom;

  /// Bit [escapesCull] is set when something below a box can show or take a
  /// pointer outside the box's extent (above it, through a transform, out of
  /// a fixed position), so culling must still walk into it. Bit
  /// [escapesSkip] is set when that something hangs off an in-flow child, so
  /// the painter may not skip children by their position.
  late Uint8List escapes;

  /// The pieces a box was split into between the columns of a multi-column
  /// container, by node: the left, top, width and height of each from the
  /// box's own border box, four numbers each, in column order. A box laid
  /// out again starts whole.
  final Map<int, Float64List> fragments = {};

  /// Where the rules of a multi-column container stand, by node: the left
  /// of its content box, its columns' width and gap, their count, 1 when
  /// they run from the right, 1 when the last row reaches the content box's
  /// bottom (no spanner under it), then the top, height and number of columns
  /// holding content of each row of columns, from the box's own border box.
  /// A box laid out again loses them.
  final Map<int, Float64List> columnRules = {};

  /// The boxes of the `colgroup` and `col` elements of a table, by node:
  /// the element, 1 for a `colgroup`, then the left, top, width and height
  /// of its box from the table's border box, six numbers each, groups
  /// first. A box laid out again loses them.
  final Map<int, Float64List> tableColumns = {};

  /// The grid lines of tables whose borders collapse, by table: the count
  /// of columns and of rows, the x of each line between columns from the
  /// left, then the y of each line between rows, from the table's border
  /// box, for the borders to be painted on. A box laid out again loses them.
  final Map<int, Float64List> collapsedLines = {};

  /// How far the content of a box reaches, relative to its border box and
  /// whether it clips or not: the extent a scroll container can scroll over.
  late Float32List contentRight;
  late Float32List contentBottom;

  /// The same reach counting only what is in flow: boxes placed out of flow
  /// add to the scrollable overflow of their containing block alone, which a
  /// box between the two does not show.
  late Float32List flowRight;
  late Float32List flowBottom;

  /// For a box holding out-of-flow boxes whose containing block lies
  /// outside it: how far the absolutely positioned ones and the fixed ones
  /// reach, right and bottom from its border box's top left, negative
  /// infinity for neither. Its [contentRight] and [contentBottom] leave them
  /// out; the boxes above pass them on to the containing block, which
  /// counts them (see `ScrollOverflow`).
  final Map<
    int,
    ({
      double absoluteRight,
      double absoluteBottom,
      double fixedRight,
      double fixedBottom,
    })
  >
  escapingReach = {};

  /// Positions of floating-free "static" placement for out-of-flow boxes.
  late Float32List staticX;
  late Float32List staticY;

  /// One more than the block whose line set [staticX] and [staticY] of an
  /// out-of-flow box met in its text, which they are measured from, and
  /// where [staticX] is the edge the box starts at (see [staticReadsRight]).
  /// 0 when its parent's flow placed it.
  late Int32List staticLine;

  /// 1 when [staticX] of a box met in a line is its right edge, as the line
  /// reads from the right where the box was met.
  late Uint8List staticReadsRight;

  /// A second layout each box keeps beside the one its lanes hold (see
  /// `LayoutMemo`): its constraints, [memoKeyFields] a box, as the cache
  /// lanes hold them.
  late Float32List memoKey;

  /// What that layout gave the box itself, [memoOutFields] a box.
  late Float64List memoOut;

  /// Its cache flags, height flags, collapse-through and escapes, four a box.
  late Uint8List memoBytes;

  /// Bits of `LayoutMemo` about the two layouts of a box.
  late Uint8List memoState;

  /// The caption room and escaping reach of that layout, by node.
  final Map<int, (double, double)> memoCaptionRoom = {};
  final Map<
    int,
    ({
      double absoluteRight,
      double absoluteBottom,
      double fixedRight,
      double fixedBottom,
    })
  >
  memoEscapingReach = {};

  static const int memoKeyFields = 4;
  static const int memoOutFields = 20;
  static const int memoByteFields = 4;

  static const int escapesCull = 1;
  static const int escapesSkip = 2;

  /// Set on a box whose own children are not in vertical order, such as a
  /// multi-column container's; it is not passed up to the boxes around it.
  static const int escapesUnordered = 4;

  static const int heightUnsafe = 1;
  static const int heightPercent = 2;
  static const int heightPercentBelow = 4;

  /// The box's content stays put when the box grows past it, but not when
  /// it shrinks below: a flex column whose items keep their size.
  static const int heightGrowsOnly = 8;

  static const int cacheValid = 1;
  static const int cacheShrink = 2;

  /// The box neither read nor added floats of its formatting context.
  static const int cacheFloatFree = 4;

  /// The box's layout did not read the width of its containing block, so
  /// it holds in one of any width.
  static const int cacheWidthFree = 8;

  var _nextRunId = 0;

  int nextRunId() => _nextRunId++;

  /// Grows every lane to hold [count] nodes.
  void ensure(int count) {
    if (count <= _capacity) return;
    var next = _capacity * 2;
    while (next < count) {
      next *= 2;
    }
    final old = _capacity;
    marginTop = _grow(marginTop, next, old);
    marginBottom = _grow(marginBottom, next, old);
    marginTopNegative = _grow(marginTopNegative, next, old);
    marginBottomNegative = _grow(marginBottomNegative, next, old);
    marginLeft = _grow(marginLeft, next, old);
    marginRight = _grow(marginRight, next, old);
    baseline = _grow(baseline, next, old);
    lastBaseline = _grow(lastBaseline, next, old);
    offsetX = _grow(offsetX, next, old);
    offsetY = _grow(offsetY, next, old);
    cacheWidth = _grow(cacheWidth, next, old);
    cacheForcedWidth = _grow(cacheForcedWidth, next, old);
    cacheForcedHeight = _grow(cacheForcedHeight, next, old);
    cacheContainingHeight = _grow(cacheContainingHeight, next, old);
    contentHeight = _grow(contentHeight, next, old);
    flowHeight = _grow(flowHeight, next, old);
    minContent = _grow(minContent, next, old);
    maxContent = _grow(maxContent, next, old);
    staticX = _grow(staticX, next, old);
    overflowRight = _grow(overflowRight, next, old);
    overflowBottom = _grow(overflowBottom, next, old);
    contentRight = _grow(contentRight, next, old);
    contentBottom = _grow(contentBottom, next, old);
    flowRight = _grow(flowRight, next, old);
    flowBottom = _grow(flowBottom, next, old);
    staticY = _grow(staticY, next, old);
    staticLine = Int32List(next)..setRange(0, old, staticLine);
    staticReadsRight = Uint8List(next)..setRange(0, old, staticReadsRight);
    escapes = Uint8List(next)..setRange(0, old, escapes);
    cacheFlags = Uint8List(next)..setRange(0, old, cacheFlags);
    collapsesThrough = Uint8List(next)..setRange(0, old, collapsesThrough);
    heightFlags = Uint8List(next)..setRange(0, old, heightFlags);
    intrinsicStamp = Int32List(next)..setRange(0, old, intrinsicStamp);
    intrinsicCleanEpoch = Int32List(next)
      ..setRange(0, old, intrinsicCleanEpoch);
    contentMin = _grow64(contentMin, next, old);
    contentMinStamp = Int32List(next)..setRange(0, old, contentMinStamp);
    contentMinCleanEpoch = Int32List(next)
      ..setRange(0, old, contentMinCleanEpoch);
    replacedWidth = _grow64(replacedWidth, next, old);
    replacedHeight = _grow64(replacedHeight, next, old);
    replacedKind = Uint8List(next)..setRange(0, old, replacedKind);
    replacedStamp = Int32List(next)..setRange(0, old, replacedStamp);
    replacedCleanEpoch = Int32List(next)..setRange(0, old, replacedCleanEpoch);
    memoKey = Float32List(next * memoKeyFields)
      ..setRange(0, old * memoKeyFields, memoKey);
    memoOut = Float64List(next * memoOutFields)
      ..setRange(0, old * memoOutFields, memoOut);
    memoBytes = Uint8List(next * memoByteFields)
      ..setRange(0, old * memoByteFields, memoBytes);
    memoState = Uint8List(next)..setRange(0, old, memoState);
    _capacity = next;
    baseline.fillRange(old, next, double.nan);
    lastBaseline.fillRange(old, next, double.nan);
  }

  /// Forgets every box from [first] up to [end], whose nodes the document
  /// drops ([DocumentArena.truncate]): their lanes read as freshly grown
  /// ones, so the nodes that take their indices are laid out anew. Lanes
  /// past [end] were never written since they were grown or last forgotten.
  void forgetFrom(int first, int end) {
    for (var node = first; node < end; node++) {
      runs.remove(node);
      heldFloats.remove(node);
      reachedFloats.remove(node);
      lastRuns.remove(node);
      paintItems.remove(node);
      outOfFlow.remove(node);
      autoMargins.remove(node);
      gridTracks.remove(node);
      captionRoom.remove(node);
      legendBands.remove(node);
      pictureDrops.remove(node);
      escapingReach.remove(node);
      memoCaptionRoom.remove(node);
      memoEscapingReach.remove(node);
    }
    end = math.min(end, _capacity);
    if (first >= end) return;
    for (final lane in [
      marginTop,
      marginBottom,
      marginTopNegative,
      marginBottomNegative,
      marginLeft,
      marginRight,
      offsetX,
      offsetY,
      cacheWidth,
      cacheForcedWidth,
      cacheForcedHeight,
      cacheContainingHeight,
      flowHeight,
      minContent,
      maxContent,
      staticX,
      overflowRight,
      overflowBottom,
      contentRight,
      contentBottom,
      flowRight,
      flowBottom,
      staticY,
    ]) {
      lane.fillRange(first, end, 0);
    }
    baseline.fillRange(first, end, double.nan);
    lastBaseline.fillRange(first, end, double.nan);
    contentHeight.fillRange(first, end, double.nan);
    for (final lane in [contentMin, replacedWidth, replacedHeight]) {
      lane.fillRange(first, end, 0);
    }
    for (final lane in [
      staticLine,
      intrinsicStamp,
      intrinsicCleanEpoch,
      contentMinStamp,
      contentMinCleanEpoch,
      replacedStamp,
      replacedCleanEpoch,
    ]) {
      lane.fillRange(first, end, 0);
    }
    for (final lane in [
      staticReadsRight,
      escapes,
      cacheFlags,
      collapsesThrough,
      heightFlags,
      replacedKind,
      memoState,
    ]) {
      lane.fillRange(first, end, 0);
    }
    memoBytes.fillRange(first * memoByteFields, end * memoByteFields, 0);
  }

  /// Nodes the lanes hold now.
  int get capacity => _capacity;

  /// Lets go of every lane and inline run, for a page nobody looks at; the
  /// next layout grows the lanes again and lays every box out anew.
  void release() {
    runs.clear();
    heldFloats.clear();
    reachedFloats.clear();
    paintItems.clear();
    outOfFlow.clear();
    autoMargins.clear();
    gridTracks.clear();
    captionRoom.clear();
    legendBands.clear();
    escapingReach.clear();
    memoCaptionRoom.clear();
    memoEscapingReach.clear();
    _allocate(_releasedCapacity);
    epoch++;
  }

  static const _releasedCapacity = 64;

  /// Marks every cached layout stale.
  void invalidateAll() {
    cacheFlags.fillRange(0, cacheFlags.length, 0);
    epoch++;
    invalidations++;
  }

  /// How many times [invalidateAll] dropped every cached layout.
  int invalidations = 0;

  void _allocate(int capacity) {
    _capacity = capacity;
    marginTop = Float32List(capacity);
    marginBottom = Float32List(capacity);
    marginTopNegative = Float32List(capacity);
    marginBottomNegative = Float32List(capacity);
    marginLeft = Float32List(capacity);
    marginRight = Float32List(capacity);
    baseline = Float32List(capacity)..fillRange(0, capacity, double.nan);
    lastBaseline = Float32List(capacity)..fillRange(0, capacity, double.nan);
    offsetX = Float32List(capacity);
    offsetY = Float32List(capacity);
    cacheWidth = Float32List(capacity);
    cacheForcedWidth = Float32List(capacity);
    cacheForcedHeight = Float32List(capacity);
    cacheContainingHeight = Float32List(capacity);
    contentHeight = Float32List(capacity)..fillRange(0, capacity, double.nan);
    flowHeight = Float32List(capacity);
    escapes = Uint8List(capacity);
    cacheFlags = Uint8List(capacity);
    collapsesThrough = Uint8List(capacity);
    heightFlags = Uint8List(capacity);
    minContent = Float32List(capacity);
    maxContent = Float32List(capacity);
    intrinsicStamp = Int32List(capacity);
    intrinsicCleanEpoch = Int32List(capacity);
    contentMin = Float64List(capacity);
    contentMinStamp = Int32List(capacity);
    contentMinCleanEpoch = Int32List(capacity);
    replacedWidth = Float64List(capacity);
    replacedHeight = Float64List(capacity);
    replacedKind = Uint8List(capacity);
    replacedStamp = Int32List(capacity);
    replacedCleanEpoch = Int32List(capacity);
    staticX = Float32List(capacity);
    overflowRight = Float32List(capacity);
    overflowBottom = Float32List(capacity);
    contentRight = Float32List(capacity);
    contentBottom = Float32List(capacity);
    flowRight = Float32List(capacity);
    flowBottom = Float32List(capacity);
    staticY = Float32List(capacity);
    staticLine = Int32List(capacity);
    staticReadsRight = Uint8List(capacity);
    memoKey = Float32List(capacity * memoKeyFields);
    memoOut = Float64List(capacity * memoOutFields);
    memoBytes = Uint8List(capacity * memoByteFields);
    memoState = Uint8List(capacity);
  }

  static Float32List _grow(Float32List lane, int capacity, int used) =>
      Float32List(capacity)..setRange(0, used, lane);

  /// For sizes read back as they were measured, without rounding.
  static Float64List _grow64(Float64List lane, int capacity, int used) =>
      Float64List(capacity)..setRange(0, used, lane);
}
