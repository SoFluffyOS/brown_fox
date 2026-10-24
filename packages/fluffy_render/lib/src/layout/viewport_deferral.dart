import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// What [ViewportDeferral.enterBox] saved for a box's content.
typedef DeferralFrame = ({bool active, double limit, double flowY});

/// Viewport-first layout. A block box that starts below [limit] and was not
/// laid out for its current inputs gets an estimated height instead of a
/// layout, so a long page lays out and shapes only what is near the view.
/// Content before an estimate is laid out exactly, so the view never moves
/// when an estimate is corrected; a later pass with a lower limit, or one
/// that targets a box, lays out more.
///
/// Boxes holding an estimate somewhere below are marked partial and never
/// reused from the cache, so once every box is laid out the result equals a
/// full layout.
final class ViewportDeferral {
  ViewportDeferral(this.engine);

  final LayoutEngine engine;

  var _capacity = 0;
  Uint8List _deferred = Uint8List(0);
  Uint8List _partial = Uint8List(0);
  Int32List _exactPass = Int32List(0);
  Float32List _lastHeight = Float32List(0);
  Int32List _scanPass = Int32List(0);
  Uint8List _scanOutOfFlow = Uint8List(0);
  Int32List _scanChars = Int32List(0);
  Int32List _scanBlocks = Int32List(0);
  Uint8List _flowLike = Uint8List(0);

  /// Document y below which a block box may be estimated.
  double limit = double.infinity;

  /// Whether the flow being laid out may estimate its block children.
  bool active = false;

  /// Set by a block flow just before it lays out a child it may estimate.
  bool candidate = false;

  /// Document y of the top of the box being laid out, never below where it
  /// really is: a flex or grid item reads its container's top.
  double flowY = 0;

  /// Boxes estimated in the current pass.
  int count = 0;

  /// The limit of the last pass, or infinity when it estimated nothing.
  double laidOutTo = double.infinity;

  /// Whether the last pass laid out every box.
  bool get isComplete => laidOutTo == double.infinity;

  /// Boxes estimated since the engine was made, for tests and profiling.
  int estimated = 0;

  /// Off, every pass lays out everything; tests compare the two.
  bool enabled = true;

  var _holding = false;
  final Set<int> _hold = {};

  /// Whether the current pass may estimate anything at all.
  var _passDefers = false;

  void ensure(int length) {
    if (length <= _capacity) return;
    var next = math.max(_capacity * 2, 1024);
    while (next < length) {
      next *= 2;
    }
    final used = _capacity;
    _deferred = Uint8List(next)..setRange(0, used, _deferred);
    _partial = Uint8List(next)..setRange(0, used, _partial);
    _exactPass = Int32List(next)..setRange(0, used, _exactPass);
    _lastHeight = (Float32List(next)..setRange(0, used, _lastHeight))
      ..fillRange(used, next, double.nan);
    _scanPass = Int32List(next)..setRange(0, used, _scanPass);
    _scanOutOfFlow = Uint8List(next)..setRange(0, used, _scanOutOfFlow);
    _scanChars = Int32List(next)..setRange(0, used, _scanChars);
    _scanBlocks = Int32List(next)..setRange(0, used, _scanBlocks);
    _flowLike = Uint8List(next)..setRange(0, used, _flowLike);
    _capacity = next;
  }

  /// Starts a layout pass that may estimate blocks below [until]. With a
  /// [target], nothing is estimated until the boxes that settle the
  /// target's geometry are laid out.
  void beginPass({required double until, int target = DocumentArena.noNode}) {
    ensure(engine.arena.length);
    count = 0;
    candidate = false;
    flowY = 0;
    _hold.clear();
    _holding = false;
    limit = switch (enabled) {
      true => until,
      false => double.infinity,
    };
    if (target != DocumentArena.noNode && limit.isFinite) {
      final holdFrom = _holdRoot(target);
      switch (holdFrom) {
        case null:
          limit = double.infinity;
        case final node:
          var cursor = node;
          while (cursor != DocumentArena.noNode) {
            _hold.add(cursor);
            cursor = engine.arena.flatParent(cursor);
          }
          _holding = true;
      }
    }
    _passDefers = limit.isFinite;
    active = _passDefers;
  }

  /// Ends the pass; [laidOutTo] tells what it covered.
  void endPass() {
    active = false;
    _passDefers = false;
    candidate = false;
    _holding = false;
    laidOutTo = switch (count == 0) {
      true => double.infinity,
      false => limit,
    };
  }

  /// The outermost box whose layout settles [target]'s geometry: the target
  /// itself unless a flex, grid or table box above it places it. `null`
  /// when an out-of-flow box is on the way, which only a full pass settles.
  int? _holdRoot(int target) {
    var root = target;
    var cursor = target;
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      final style = engine.style(cursor);
      if (style.isOutOfFlow) return null;
      final places = cursor != target && !_stacksInOrder(cursor, style);
      if (places) root = cursor;
      cursor = engine.arena.flatParent(cursor);
    }
    return root;
  }

  bool isDeferred(int node) => node < _capacity && _deferred[node] != 0;

  bool isPartial(int node) => node < _capacity && _partial[node] != 0;

  /// Called as [node]'s layout starts; returns what [exit] needs.
  int enter(int node) {
    _deferred[node] = 0;
    // A box laid out exactly earlier in this pass and again now, as a grid
    // or table stretches it to its row, keeps what it was.
    final settled = _exactPass[node] == engine.pass;
    if (count != 0 && !settled) _exactPass[node] = -1;
    return count;
  }

  /// Called as [node]'s layout ends, with what [enter] returned.
  void exit(int node, int countAtEntry) {
    final deferredInside = count != countAtEntry;
    _partial[node] = switch (deferredInside) {
      true => 1,
      false => 0,
    };
    if (!deferredInside) _lastHeight[node] = engine.height(node);
    if (deferredInside) _exactPass[node] = -1;
    if (countAtEntry == 0 && !deferredInside) _exactPass[node] = engine.pass;
    _release(node);
  }

  /// Called when [node]'s cached layout is reused.
  void reused(int node) {
    _deferred[node] = 0;
    _exactPass[node] = switch (count == 0) {
      true => engine.pass,
      false => -1,
    };
    _release(node);
  }

  void _release(int node) {
    if (_holding && _hold.contains(node)) _holding = false;
  }

  /// Called before [node]'s content is laid out; returns what [leaveBox]
  /// restores. A table cell, a button and a replaced box lay their content
  /// out whole; a box that sizes by its content's width may estimate, as
  /// intrinsic widths do not come from layout. A box that scrolls
  /// estimates what lies past its own view, below its scroll offset.
  DeferralFrame enterBox(
    int node,
    ComputedStyle style, {
    required bool replaced,
    required double? contentHeight,
  }) {
    final saved = (active: active, limit: limit, flowY: flowY);
    final wholeContent =
        !_passDefers ||
        replaced ||
        style.display == Kw.tableCell ||
        engine.arena.tagAtom[node] == Atoms.button;
    if (wholeContent) {
      active = false;
      return saved;
    }
    if (!_isScrollFrame(node, style)) return saved;
    // The box shows its content from its scroll offset down, as far as its
    // own height and, where the page's view reaches into it, that view.
    final scroll = engine.scrollOffsets[node]?.dy ?? 0;
    final ownView = switch (contentHeight) {
      final height? => scroll + height * (1 + aheadScreens),
      null => double.infinity,
    };
    final pageView = switch (saved.active) {
      true => saved.limit - saved.flowY + scroll,
      false => double.infinity,
    };
    limit = math.min(ownView, pageView);
    flowY = 0;
    active = limit.isFinite;
    return saved;
  }

  /// Restores what [enterBox] changed.
  void leaveBox(DeferralFrame saved) {
    active = saved.active;
    limit = saved.limit;
    flowY = saved.flowY;
  }

  /// How many screens past the view a viewport pass lays out.
  static const double aheadScreens = 1.5;

  /// Whether [node] shows its content through a view of its own: it scrolls,
  /// or a script scrolled it. The root and the body scroll the viewport.
  bool _isScrollFrame(int node, ComputedStyle style) {
    if (!style.clipsContent) return false;
    final tag = engine.arena.tagAtom[node];
    if (tag == Atoms.html || tag == Atoms.body) return false;
    final scrolls =
        _scrollsAxis(style.overflowX) || _scrollsAxis(style.overflowY);
    return scrolls || engine.scrollOffsets.containsKey(node);
  }

  static bool _scrollsAxis(int overflow) =>
      overflow == Kw.auto || overflow == Kw.scroll;

  /// Estimates [node] instead of laying it out when it starts below the limit
  /// and holds no out-of-flow box placed against something outside it. Writes its box, margins and extents as a
  /// layout would and returns whether it did.
  bool tryDefer(
    int node,
    ComputedStyle style,
    double containingWidth,
    double? forcedWidth,
  ) {
    final metrics = BoxMetrics(style, containingWidth);
    final top = flowY + math.min(0.0, metrics.marginTop);
    if (!mayEstimateAt(top)) return false;
    return estimate(node, style, containingWidth, forcedWidth);
  }

  /// Whether a box that starts no higher than the document y [top] may be
  /// estimated now. A flex, grid or table box asks once for each line, row
  /// or track it is about to lay out, so a line is either exact or estimated.
  bool mayEstimateAt(double top) => active && !_holding && top > limit;

  /// Estimates [node] where its container already knows it starts below
  /// the limit: writes its box, margins and extents as a layout would and
  /// returns whether it did. A box holding an out-of-flow box placed
  /// against something outside it is laid out instead.
  bool estimate(
    int node,
    ComputedStyle style,
    double containingWidth,
    double? forcedWidth,
  ) {
    final metrics = BoxMetrics(style, containingWidth);
    _scan(node);
    if (_scanOutOfFlow[node] != 0) return false;
    final width = math.max(
      0.0,
      forcedWidth ?? _width(style, metrics, containingWidth),
    );
    final known = _lastHeight[node];
    final height = switch (known.isNaN) {
      true => _estimateHeight(node, style, metrics, width),
      false => known,
    };
    final store = engine.store;
    engine.setSize(node, width, height);
    store.marginTop[node] = metrics.marginTop;
    store.marginBottom[node] = metrics.marginBottom;
    store.marginTopNegative[node] = math.min(metrics.marginTop, 0.0);
    store.marginBottomNegative[node] = math.min(metrics.marginBottom, 0.0);
    store.marginLeft[node] = metrics.marginLeft;
    store.marginRight[node] = metrics.marginRight;
    store.collapsesThrough[node] = 0;
    store.baseline[node] = double.nan;
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    store.escapes[node] = 0;
    store.overflowRight[node] = width;
    store.overflowBottom[node] = height;
    store.contentRight[node] = width;
    store.contentBottom[node] = height;
    store.cacheFlags[node] = 0;
    _deferred[node] = 1;
    _partial[node] = 0;
    _exactPass[node] = -1;
    count++;
    estimated++;
    return true;
  }

  /// Gives the estimated [node] the [height] its container settled on, as a
  /// flex item clamped to its minimum and maximum.
  void resizeEstimate(int node, double height) {
    final store = engine.store;
    engine.setSize(node, engine.width(node), height);
    store.overflowBottom[node] = height;
    store.contentBottom[node] = height;
  }

  /// Records whether the flex, grid or table box [node] places its items in
  /// order down the page, so an estimate after an item cannot move it.
  void setFlowLike(int node, {required bool value}) {
    _flowLike[node] = switch (value) {
      true => 1,
      false => 0,
    };
  }

  /// A table row whose cells were all estimated, or [estimated] false for
  /// one laid out: rows are placed by their table, never laid out alone.
  void markRow(int row, {required bool estimated}) {
    _deferred[row] = switch (estimated) {
      true => 1,
      false => 0,
    };
  }

  double _width(
    ComputedStyle style,
    BoxMetrics metrics,
    double containingWidth,
  ) {
    if (style.kindOf(Prop.width) != ValueKind.length) {
      return containingWidth - metrics.marginWidth;
    }
    final specified = style.lengthOf(Prop.width, containingWidth);
    return switch (style.boxSizing == Kw.borderBox) {
      true => specified,
      false => specified + metrics.extraWidth,
    };
  }

  /// A height from the text below [node]: its characters set in lines of
  /// the box's width, plus a line for each block.
  double _estimateHeight(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    double width,
  ) {
    final hasFixedHeight =
        style.kindOf(Prop.height) == ValueKind.length &&
        style.percentOf(Prop.height) == 0;
    if (hasFixedHeight) {
      final specified = style.pxOf(Prop.height);
      return switch (style.boxSizing == Kw.borderBox) {
        true => math.max(specified, metrics.extraHeight),
        false => specified + metrics.extraHeight,
      };
    }
    final contentWidth = math.max(1.0, width - metrics.extraWidth);
    final charWidth = style.fontSize * 0.5;
    final lines =
        (_scanChars[node] * charWidth / contentWidth).ceil() +
        _scanBlocks[node];
    return lines * style.lineHeightPx + metrics.extraHeight;
  }

  static const int _escapingAbsolute = 1;
  static const int _escapingFixed = 2;

  /// Counts what is below [node] once per pass: whether an out-of-flow box
  /// is placed against something outside it, its characters of text and its
  /// block boxes.
  void _scan(int node) {
    if (_scanPass[node] == engine.pass) return;
    _scanPass[node] = engine.pass;
    final arena = engine.arena;
    var outOfFlow = 0;
    var chars = 0;
    var blocks = 0;
    if (arena.tagAtom[node] == Atoms.text) {
      chars = switch (arena.textOverrides[node]) {
        final String text => text.length,
        null => arena.sourceLength[node],
      };
    }
    if (arena.isElement(node)) {
      final style = engine.style(node);
      if (!style.isDisplayNone) {
        if (style.display != Kw.inline) blocks = 1;
        void add(int child) {
          _scan(child);
          outOfFlow |= _scanOutOfFlow[child];
          chars += _scanChars[child];
          blocks += _scanBlocks[child];
        }

        final hasPseudo = arena.pseudoNodes.isNotEmpty;
        if (hasPseudo) {
          final before = arena.pseudoOf(node, before: true);
          if (before != DocumentArena.noNode) add(before);
        }
        var child = arena.flatFirstChild(node);
        while (child != DocumentArena.noNode) {
          add(child);
          child = arena.flatNextSibling(child);
        }
        if (hasPseudo) {
          final after = arena.pseudoOf(node, before: false);
          if (after != DocumentArena.noNode) add(after);
        }
        // A positioned box holds the absolute boxes below it: they show
        // where it is, so they wait with it. A fixed box shows wherever
        // its box is in the tree.
        final position = style.position;
        if (position != Kw.staticPosition) outOfFlow &= ~_escapingAbsolute;
        if (position == Kw.absolute) outOfFlow |= _escapingAbsolute;
        if (position == Kw.fixed) outOfFlow |= _escapingFixed;
      }
    }
    _scanOutOfFlow[node] = outOfFlow;
    _scanChars[node] = chars;
    _scanBlocks[node] = blocks;
  }

  /// Whether the last pass gave [node] its exact place and size, the same a
  /// full layout gives. Inexact are boxes in or after an estimate, boxes
  /// placed by a flex, grid or table box that holds one, and out-of-flow
  /// boxes while anything is estimated.
  bool isExact(int node) {
    if (isComplete) return true;
    final arena = engine.arena;
    if (node >= _capacity) return false;
    var cursor = node;
    while (true) {
      if (cursor == DocumentArena.noNode || !arena.isElement(cursor)) {
        return false;
      }
      if (_deferred[cursor] != 0) return false;
      if (engine.style(cursor).isOutOfFlow) return false;
      if (_exactPass[cursor] == engine.pass) break;
      cursor = arena.flatParent(cursor);
    }
    var parent = arena.flatParent(cursor);
    while (parent != DocumentArena.noNode && arena.isElement(parent)) {
      final style = engine.style(parent);
      if (_deferred[parent] != 0 || style.isOutOfFlow) return false;
      final settled = _exactPass[parent] == engine.pass;
      if (!settled && !_stacksInOrder(parent, style)) return false;
      parent = arena.flatParent(parent);
    }
    return true;
  }

  /// Whether an estimate below a child of [node] leaves the child where it
  /// is: block flow, a flex, grid or table box that placed its items in
  /// order, and boxes that only pass their children on (`display:
  /// contents`, table rows).
  bool _stacksInOrder(int node, ComputedStyle style) {
    final display = style.display;
    final passesOn = display == Kw.contents || display == Kw.tableRow;
    return passesOn || _flowLike[node] != 0 || _isBlockFlow(node, style);
  }

  /// Whether [node] stacks its children in block flow, where an estimate
  /// below a child cannot move it.
  bool _isBlockFlow(int node, ComputedStyle style) {
    final display = style.display;
    final flows =
        display == Kw.block || display == Kw.listItem || display == Kw.inline;
    return flows && engine.arena.tagAtom[node] != Atoms.button;
  }
}
