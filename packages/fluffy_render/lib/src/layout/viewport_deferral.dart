import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';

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
  Int32List _layoutPass = Int32List(0);
  Float32List _lastHeight = Float32List(0);
  Int32List _scanStamp = Int32List(0);
  Uint8List _scanOutOfFlow = Uint8List(0);
  Int32List _scanChars = Int32List(0);
  Int32List _scanBlocks = Int32List(0);
  Uint8List _flowLike = Uint8List(0);
  Int32List _staticPass = Int32List(0);
  Uint8List _scanRises = Uint8List(0);
  Uint8List _scanFloats = Uint8List(0);
  Uint8List _scanHolds = Uint8List(0);
  Float64List _ownView = Float64List(0);
  Float64List _ownViewScroll = Float64List(0);
  Int32List _inner = Int32List(0);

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

  /// Flex columns above the target that the pass took to stack their
  /// items before laying them out once had told, see [setFlowLike].
  final Set<int> _guessedStacks = {};
  var _holdTarget = DocumentArena.noNode;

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
    _layoutPass = Int32List(next)..setRange(0, used, _layoutPass);
    _lastHeight = (Float32List(next)..setRange(0, used, _lastHeight))
      ..fillRange(used, next, double.nan);
    _scanStamp = Int32List(next)..setRange(0, used, _scanStamp);
    _scanOutOfFlow = Uint8List(next)..setRange(0, used, _scanOutOfFlow);
    _scanChars = Int32List(next)..setRange(0, used, _scanChars);
    _scanBlocks = Int32List(next)..setRange(0, used, _scanBlocks);
    _flowLike = Uint8List(next)..setRange(0, used, _flowLike);
    _staticPass = Int32List(next)..setRange(0, used, _staticPass);
    _scanRises = Uint8List(next)..setRange(0, used, _scanRises);
    _scanFloats = Uint8List(next)..setRange(0, used, _scanFloats);
    _scanHolds = Uint8List(next)..setRange(0, used, _scanHolds);
    _ownView = (Float64List(next)..setRange(0, used, _ownView))
      ..fillRange(used, next, double.nan);
    _ownViewScroll = Float64List(next)..setRange(0, used, _ownViewScroll);
    _inner = Int32List(next)..setRange(0, used, _inner);
    _capacity = next;
  }

  /// Forgets the boxes from [first] up to [end], whose nodes the document
  /// drops ([DocumentArena.truncate]).
  void forgetFrom(int first, int end) {
    end = math.min(end, _capacity);
    if (first < end) {
      for (final lane in [
        _deferred,
        _partial,
        _scanOutOfFlow,
        _flowLike,
        _scanRises,
        _scanFloats,
        _scanHolds,
      ]) {
        lane.fillRange(first, end, 0);
      }
      for (final lane in [
        _exactPass,
        _layoutPass,
        _scanStamp,
        _scanChars,
        _scanBlocks,
        _staticPass,
        _inner,
      ]) {
        lane.fillRange(first, end, 0);
      }
      _lastHeight.fillRange(first, end, double.nan);
      _ownView.fillRange(first, end, double.nan);
      _ownViewScroll.fillRange(first, end, 0);
    }
    _hold.removeWhere((node) => node >= first);
    _guessedStacks.removeWhere((node) => node >= first);
    _chain.removeWhere((node) => node >= first);
    _before.removeWhere((node) => node >= first);
  }

  /// Starts a layout pass that may estimate blocks below [until]. With a
  /// [target], nothing is estimated until the boxes that settle the
  /// target's geometry are laid out.
  void beginPass({required double until, int target = DocumentArena.noNode}) {
    ensure(engine.arena.length);
    _checkScans();
    count = 0;
    candidate = false;
    flowY = 0;
    _hold.clear();
    _guessedStacks.clear();
    _holding = false;
    _wholeOutOfFlow = false;
    _mayRise = false;
    limit = switch (enabled) {
      true => until,
      false => double.infinity,
    };
    _chain.clear();
    _before.clear();
    _offsetRoot = DocumentArena.noNode;
    _widthUnsure = false;
    _widthPass = widthOnly && target != DocumentArena.noNode && limit.isFinite;
    if (_widthPass) {
      var cursor = target;
      while (cursor != DocumentArena.noNode) {
        _chain.add(cursor);
        cursor = engine.arena.flatParent(cursor);
      }
      if (_chain.contains(offsetWithin) && offsetWithin != target) {
        _offsetRoot = offsetWithin;
        _collectBefore(target);
      }
    }
    if (target != DocumentArena.noNode && limit.isFinite && !_widthPass) {
      _holdTarget = target;
      final (:root, :viaOutOfFlow) = _holdRoot(target);
      var cursor = root;
      while (cursor != DocumentArena.noNode) {
        _hold.add(cursor);
        cursor = engine.arena.flatParent(cursor);
      }
      _holding = root != DocumentArena.noNode;
      _wholeOutOfFlow = viaOutOfFlow;
    }
    _passDefers = limit.isFinite;
    _keepsOwnViews =
        _passDefers && target == DocumentArena.noNode && !_widthPass;
    active = _passDefers;
  }

  /// Whether the pass may keep a box that scrolls as laid out though it
  /// holds estimates past its own view: the pass estimates, and does not
  /// lay out for a box a script reads.
  var _keepsOwnViews = false;

  /// Set before a pass that targets a box only for its width, as a
  /// `clientWidth` or `offsetWidth` read needs: the pass lays out the
  /// target and its ancestors and may estimate everything else, before the
  /// target as after it, since how tall a box is never makes another box
  /// wider. [widthSettled] tells whether that held.
  bool widthOnly = false;

  /// Set with [widthOnly] for a read of where the target sits in this
  /// box, its offset parent, as `offsetTop` and `offsetLeft` read it: what
  /// the box holds before the target is laid out too, since the heights
  /// of what is above the target in it place it, and the rest may be
  /// estimated as for a width. [offsetSettled] tells whether that held.
  int offsetWithin = DocumentArena.noNode;

  var _widthPass = false;
  var _widthUnsure = false;
  final Set<int> _chain = {};

  /// The boxes of [offsetWithin] before the target: for each box from the
  /// target up to [offsetWithin], those before it among its parent's.
  final Set<int> _before = {};
  var _offsetRoot = DocumentArena.noNode;

  void _collectBefore(int target) {
    final arena = engine.arena;
    var cursor = target;
    while (cursor != _offsetRoot && cursor != DocumentArena.noNode) {
      final parent = arena.flatParent(cursor);
      if (parent == DocumentArena.noNode) return;
      final before = arena.pseudoOf(parent, before: true);
      if (before != DocumentArena.noNode && before != cursor) {
        _before.add(before);
      }
      var sibling = arena.flatFirstChild(parent);
      while (sibling != DocumentArena.noNode && sibling != cursor) {
        _before.add(sibling);
        sibling = arena.flatNextSibling(sibling);
      }
      cursor = parent;
    }
  }

  /// Whether [node] is one of the boxes before the target in its offset
  /// parent, or inside one.
  bool _isBeforeTarget(int node) {
    if (_offsetRoot == DocumentArena.noNode) return false;
    final arena = engine.arena;
    var cursor = node;
    while (cursor != DocumentArena.noNode && cursor != _offsetRoot) {
      if (_before.contains(cursor)) return true;
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  /// Whether the width pass just ended placed [node] in [parent], its
  /// offset parent, as a full layout places it: its width is settled, and
  /// every box before it there was laid out whole.
  bool offsetSettled(int node, int parent) {
    if (_offsetRoot != parent || !widthSettled(node)) return false;
    return !_before.any((box) => isDeferred(box) || isPartial(box));
  }

  /// Whether the width pass just ended gave [node] the width a full layout
  /// gives it: neither it nor an ancestor was estimated, and no float a
  /// box above or beside it took the place of could have moved it.
  bool widthSettled(int node) {
    if (!_widthPass || _widthUnsure || !_chain.contains(node)) return false;
    return !_chain.any(isDeferred);
  }

  /// Whether a float before [target], or before a box holding it, may
  /// reach it: a box beside a float is narrowed by it, and a width pass,
  /// which estimates what is before the target, cannot tell where the
  /// float ends, so [widthSettled] would not hold after it.
  bool floatsMayReach(int target) {
    if (!engine.styles.usesFloats) return false;
    ensure(engine.arena.length);
    _checkScans();
    final arena = engine.arena;
    var cursor = target;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final parent = arena.flatParent(cursor);
      if (parent == DocumentArena.noNode) return false;
      // Floats are shared only among the boxes of a block flow: flex,
      // grid and table boxes lay each child out in a context of its own,
      // and a box out of the flow is placed past them.
      final outOfFlow = engine.style(cursor).isOutOfFlow;
      if (outOfFlow || !_sharesFloats(parent)) {
        cursor = parent;
        continue;
      }
      final before = arena.pseudoOf(parent, before: true);
      if (before != DocumentArena.noNode && before != cursor) {
        _scan(before);
        if (_scanFloats[before] != 0) return true;
      }
      var sibling = arena.flatFirstChild(parent);
      while (sibling != DocumentArena.noNode && sibling != cursor) {
        _scan(sibling);
        if (_scanFloats[sibling] != 0) return true;
        sibling = arena.flatNextSibling(sibling);
      }
      cursor = parent;
    }
    return false;
  }

  /// Whether the children of [node] lay out in one block flow, where a
  /// float among them reaches those after it.
  bool _sharesFloats(int node) {
    if (!engine.arena.isElement(node)) return true;
    final display = engine.style(node).display;
    return display == Kw.block ||
        display == Kw.listItem ||
        display == Kw.inline;
  }

  /// Called as the block [node] is laid out among floats of its formatting
  /// context: a box beside a float is narrowed by it, and where it ends up
  /// against the float follows from the heights before it, which a width
  /// pass may have estimated.
  void besideFloats(int node) {
    if (_widthPass && count != 0 && _chain.contains(node)) {
      _widthUnsure = true;
    }
  }

  /// Whether this pass must lay [node] out rather than estimate it or
  /// leave it out: a width pass keeps the target, what holds it and, for
  /// an offset read, what comes before it in its offset parent.
  bool keeps(int node) => _widthKeeps(node);

  /// Whether a width pass must lay [node] out: it is the target or holds
  /// it, it holds a float that reaches past it into its neighbours' lines,
  /// or it is laid out already and cheap to take from the cache.
  bool _widthKeeps(int node) {
    if (!_widthPass) return false;
    if (_chain.contains(node)) return true;
    if (_isBeforeTarget(node)) return true;
    if (_scanFloats[node] != 0) return true;
    final clean =
        engine.arena.dirtyFlags[node] & DirtyFlags.layout == 0 &&
        _partial[node] == 0 &&
        engine.store.cacheFlags[node] & LayoutStore.cacheValid != 0;
    return clean;
  }

  /// Called once the flow is laid out, before the out-of-flow boxes are:
  /// where they show does not follow the flow, so they lay their content
  /// out whole unless it scrolls a view of its own, and wholly when the
  /// pass targets a box inside one.
  void beginOutOfFlow() {
    active = false;
    if (_wholeOutOfFlow) _passDefers = false;
  }

  /// Whether the target of the pass sits in an out-of-flow box.
  var _wholeOutOfFlow = false;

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
  /// itself unless a flex, grid or table box above it places it. Past an
  /// out-of-flow box it is the containing block that box is placed
  /// against; one placed against the viewport needs the flow only up to
  /// its static position, and nothing when its insets place it.
  /// [DocumentArena.noNode] when nothing has to be held.
  ({int root, bool viaOutOfFlow}) _holdRoot(int target) {
    final arena = engine.arena;
    var root = target;
    var cursor = target;
    var viaOutOfFlow = false;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final style = engine.style(cursor);
      if (style.isOutOfFlow) {
        viaOutOfFlow = true;
        final container = _containingBlock(cursor, style);
        if (container != DocumentArena.noNode) {
          root = container;
          cursor = container;
          continue;
        }
        if (!_needsStaticPosition(style)) {
          return (root: DocumentArena.noNode, viaOutOfFlow: true);
        }
        root = cursor;
        cursor = arena.flatParent(cursor);
        continue;
      }
      final places =
          cursor != target &&
          !_stacksInOrder(cursor, style) &&
          !_guessStacks(cursor, style);
      if (places) root = cursor;
      cursor = arena.flatParent(cursor);
    }
    return (root: root, viaOutOfFlow: viaOutOfFlow);
  }

  /// The box the out-of-flow box [node] is placed against, or
  /// [DocumentArena.noNode] when it is placed against the viewport: the
  /// nearest positioned box for an absolute one, and for both the nearest
  /// transformed or filtered box ([PaintOrder.containsOutOfFlow]).
  int _containingBlock(int node, ComputedStyle style) {
    if (style.position == Kw.fixed) return engine.fixedContainerOf(node);
    final arena = engine.arena;
    final root = engine.rootElement();
    var cursor = arena.flatParent(node);
    while (cursor != DocumentArena.noNode &&
        cursor != root &&
        arena.isElement(cursor)) {
      final holder = engine.style(cursor);
      if (holder.position != Kw.staticPosition ||
          engine.paintOrder.containsOutOfFlow(cursor, holder)) {
        return cursor;
      }
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// Whether an out-of-flow box takes part of its place from where the
  /// flow would have put it: both insets of an axis are `auto`.
  static bool _needsStaticPosition(ComputedStyle style) =>
      (style.isAuto(Prop.top) && style.isAuto(Prop.bottom)) ||
      (style.isAuto(Prop.left) && style.isAuto(Prop.right));

  /// Called as the flow passes the out-of-flow box [node] and records where
  /// it would have been: a pass held for it may estimate again from here.
  void placedStatic(int node) {
    if (node >= _capacity) return;
    _staticPass[node] = switch (count == 0) {
      true => engine.pass,
      false => -1,
    };
    _release(node);
  }

  bool isDeferred(int node) => node < _capacity && _deferred[node] != 0;

  bool isPartial(int node) => node < _capacity && _partial[node] != 0;

  /// Called as [node]'s layout starts; returns what [exit] needs.
  int enter(int node) {
    _deferred[node] = 0;
    _layoutPass[node] = engine.pass;
    // A box laid out exactly earlier in this pass and again now, as a grid
    // or table stretches it to its row, keeps what it was.
    final settled = _exactPass[node] == engine.pass;
    if (count != 0 && !settled) _exactPass[node] = -1;
    return count;
  }

  /// Called as [node]'s layout ends, with what [enter] returned.
  void exit(int node, int countAtEntry) {
    final deferredInside = count != countAtEntry;
    _inner[node] = count - countAtEntry;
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
    _layoutPass[node] = engine.pass;
    // A box given exactly earlier in this pass and again now, as a grid
    // stretches what holds it to its row, keeps what it was, as [enter]
    // has it.
    final settled = _exactPass[node] == engine.pass;
    _exactPass[node] = switch (count == 0 || settled) {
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
    _ownView[node] = double.nan;
    final wholeContent =
        !_passDefers ||
        replaced ||
        style.display == Kw.tableCell ||
        style.display == Kw.tableRow ||
        engine.arena.tagAtom[node] == Atoms.button ||
        !style.isAuto(Prop.columnCount) ||
        !style.isAuto(Prop.columnWidth);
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
    if (ownView.isFinite && ownView <= pageView) {
      _ownView[node] = ownView;
      _ownViewScroll[node] = scroll;
    }
    return saved;
  }

  /// Whether [node], which holds estimates, may be kept as laid out for
  /// inputs that did not change: it scrolls, and what it estimates lies past
  /// its own view, which its height and scroll offset set and the page's
  /// view does not reach into, so laying it out again gives the same
  /// result. w3.org's specifications keep their table of contents in a box
  /// fixed beside the page that scrolls on its own; each idle slice of the
  /// load laid out the part of it in view again, 140 boxes.
  bool keepsOwnView(int node, ComputedStyle style) {
    if (!_keepsOwnViews || node >= _capacity) return false;
    final ownView = _ownView[node];
    if (ownView.isNaN) return false;
    final scroll = engine.scrollOffsets[node]?.dy ?? 0;
    if (scroll != _ownViewScroll[node]) return false;
    if (!_isScrollFrame(node, style)) return false;
    final pageView = switch (active) {
      true => limit - flowY + scroll,
      false => double.infinity,
    };
    return ownView <= pageView;
  }

  /// Called when [node], kept by [keepsOwnView], is reused: the estimates it
  /// holds count for the pass as they would have, laid out again.
  void keptOwnView(int node) {
    reused(node);
    _exactPass[node] = -1;
    count += _inner[node];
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
    if (!style.isScrollContainer) return false;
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
    final metrics = BoxMetrics(style, containingWidth, engine.units);
    final top = flowY + math.min(0.0, metrics.marginTop);
    if (!mayEstimateAt(top)) return false;
    return estimate(node, style, containingWidth, forcedWidth);
  }

  /// Whether a box that starts no higher than the document y [top] may be
  /// estimated now. A flex, grid or table box asks once for each line, row
  /// or track it is about to lay out, so a line is either exact or estimated.
  bool mayEstimateAt(double top) => active && !_holding && top > limit;

  /// Whether the pass lays out what places its target and has not reached
  /// it yet.
  bool get holdsForTarget => _holding;

  /// Estimates [node] where its container already knows it starts below
  /// the limit: writes its box, margins and extents as a layout would and
  /// returns whether it did. A box holding an out-of-flow box placed
  /// against something outside it is laid out instead. Without a height
  /// of its own from an earlier layout it takes [likeHeight], that of a
  /// box like it, or one from its text.
  bool estimate(
    int node,
    ComputedStyle style,
    double containingWidth,
    double? forcedWidth, {
    double? likeHeight,
  }) {
    // A box this pass laid out already or took from the cache, which a
    // grid or flex box lays out again as it stretches it to its row, or
    // after measuring it, is laid out again too: its estimate would
    // replace what places the boxes inside it, the box a targeted pass
    // held for among them, and leave them inexact.
    if (_layoutPass[node] == engine.pass) return false;
    final metrics = BoxMetrics(style, containingWidth, engine.units);
    _scan(node);
    if (_widthKeeps(node)) return false;
    if (_scanRises[node] != 0) _mayRise = true;
    if (_scanOutOfFlow[node] != 0) return false;
    final width = math.max(
      0.0,
      forcedWidth ?? _width(style, metrics, containingWidth),
    );
    final known = _lastHeight[node];
    final height = switch (known.isNaN) {
      true => likeHeight ?? _estimateHeight(node, style, metrics, width),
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
    store.lastBaseline[node] = double.nan;
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    store.escapes[node] = 0;
    store.overflowRight[node] = width;
    store.overflowBottom[node] = height;
    store.contentRight[node] = width;
    store.contentBottom[node] = height;
    store.flowRight[node] = width;
    store.flowBottom[node] = height;
    if (store.escapingReach.isNotEmpty) store.escapingReach.remove(node);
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
    store.flowBottom[node] = height;
  }

  /// Records whether the flex, grid or table box [node] places its items in
  /// order down the page, so an estimate after an item cannot move it.
  void setFlowLike(int node, {required bool value}) {
    _flowLike[node] = switch (value) {
      true => _stacks,
      false => _placesItems,
    };
    if (!value && _guessedStacks.remove(node)) _holdThrough(node);
  }

  static const int _stacks = 1;
  static const int _placesItems = 2;

  /// Whether the flex box [node], never laid out yet, is taken to stack
  /// its items down the page: a column of no set height, as a page whose
  /// body is a column of its header, main part and footer is. A pass
  /// held for a box below it would otherwise lay out the whole page:
  /// go.dev read where a slide of its carousel was before its first frame,
  /// and the read laid out the footer and all below the slide, 494 boxes
  /// where the view took 273.
  bool _guessStacks(int node, ComputedStyle style) {
    if (_flowLike[node] != 0 || style.display != Kw.flex) return false;
    final column = style.keywordOf(Prop.flexDirection) == Kw.column;
    if (!column || !style.isAuto(Prop.height)) return false;
    _guessedStacks.add(node);
    return true;
  }

  /// Holds the pass until [node] is laid out: it was taken to stack its
  /// items, and places them as a whole instead.
  void _holdThrough(int node) {
    final arena = engine.arena;
    var cursor = _holdTarget;
    while (cursor != DocumentArena.noNode && cursor != node) {
      _hold.remove(cursor);
      cursor = arena.flatParent(cursor);
    }
    _hold.add(node);
    _holding = true;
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

  /// What [_scan] found holds while nothing in the tree, its attributes,
  /// its styles or the sheets changed: a pass that lays out further down a
  /// page than the last one finds what is below the part it reaches as it
  /// was, so it does not walk every box of the rest of the page again to
  /// estimate it. Each idle slice of a long page did, and that walk was
  /// most of the slice.
  var _scanEpoch = 1;
  var _scanInputs = (-1, -1, -1, -1, -1);

  void _checkScans() {
    final arena = engine.arena;
    final inputs = (
      arena.structureVersion,
      arena.attributeVersion,
      arena.styleFlagVersion,
      engine.store.epoch,
      engine.styles.sheetsVersion,
    );
    final dirty =
        arena.pipelineDirtyMask & (DirtyFlags.style | DirtyFlags.layout) != 0;
    if (!dirty && inputs == _scanInputs) return;
    _scanInputs = inputs;
    _scanEpoch++;
  }

  /// Whether [node] or a box below it is absolutely positioned or fixed,
  /// so the walk that lays those boxes out after the flow must go in.
  bool holdsOutOfFlow(int node) {
    if (node >= _capacity) return true;
    _scan(node);
    return _scanHolds[node] != 0;
  }

  /// Moves on whenever what [_scan] found may no longer hold: the tree,
  /// its attributes, its styles or the sheets changed. Caches of what the
  /// styled tree gives can hold while it stays.
  int get scanEpoch => _scanEpoch;

  /// Forgets what [_scan] found, as when generated boxes were given to
  /// elements styled during a pass.
  void forgetScans() => _scanEpoch++;

  /// Counts what is below [node] once while it stays as it was: whether an out-of-flow box
  /// is placed against something outside it, its characters of text and its
  /// block boxes.
  void _scan(int node) {
    if (_scanStamp[node] == _scanEpoch) return;
    _scanStamp[node] = _scanEpoch;
    final arena = engine.arena;
    var outOfFlow = 0;
    var chars = 0;
    var blocks = 0;
    var rises = 0;
    var floats = 0;
    var holds = 0;
    if (arena.tagAtom[node] == Atoms.text) {
      chars = switch (arena.textOverrides[node]) {
        final String text => text.length,
        null => arena.sourceLength[node],
      };
    }
    final waits = arena.isElement(node) && engine.styles.waitsUnstyled(node);
    if (waits) {
      // An element no rule can hide, move or take out of the flow counts
      // from the document alone, so it can stay unstyled until it is near.
      if (engine.styles.isBlockTag(arena.tagAtom[node])) blocks = 1;
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        _scan(child);
        outOfFlow |= _scanOutOfFlow[child];
        rises |= _scanRises[child];
        floats |= _scanFloats[child];
        holds |= _scanHolds[child];
        chars += _scanChars[child];
        blocks += _scanBlocks[child];
        child = arena.flatNextSibling(child);
      }
    }
    if (!waits && arena.isElement(node)) {
      final style = engine.style(node);
      if (!style.isDisplayNone) {
        if (style.display != Kw.inline) blocks = 1;
        void add(int child) {
          _scan(child);
          outOfFlow |= _scanOutOfFlow[child];
          rises |= _scanRises[child];
          floats |= _scanFloats[child];
          holds |= _scanHolds[child];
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
        if (position == Kw.absolute || position == Kw.fixed) holds = 1;
        if (_rises(style)) rises = 1;
        // Floats inside a box that starts a formatting context of its own
        // stay in it; others reach the lines and boxes after it.
        if (_startsContext(style)) floats = 0;
        if (style.isFloat) floats = 1;
      }
    }
    _scanFloats[node] = floats;
    _scanHolds[node] = holds;
    _scanRises[node] = rises;
    _scanOutOfFlow[node] = outOfFlow;
    _scanChars[node] = chars;
    _scanBlocks[node] = blocks;
  }

  /// Whether a box styled so lays its floats out in a formatting context of
  /// its own, so they cannot narrow anything outside it.
  static bool _startsContext(ComputedStyle style) {
    final display = style.display;
    final flows =
        display == Kw.block || display == Kw.listItem || display == Kw.inline;
    return !flows ||
        style.isScrollContainer ||
        style.isOutOfFlow ||
        style.isFloat;
  }

  /// Whether a box styled so may show higher than the flow puts it, or pull
  /// what follows it up: a negative vertical margin, an offset upwards, a
  /// box placed by insets, or a transform.
  static bool _rises(ComputedStyle style) {
    double length(int prop) => switch (style.isAuto(prop)) {
      true => 0.0,
      false => style.lengthOf(prop, 0),
    };
    if (length(Prop.marginTop) < 0 || length(Prop.marginBottom) < 0) {
      return true;
    }
    final position = style.position;
    if (position == Kw.absolute || position == Kw.fixed) return true;
    final offsets = position == Kw.relative || position == Kw.sticky;
    if (offsets && (length(Prop.top) < 0 || length(Prop.bottom) != 0)) {
      return true;
    }
    return style.hasTransform;
  }

  /// Whether a box estimated in this pass may show above where the flow
  /// puts it, or pull later boxes up.
  var _mayRise = false;

  /// The outermost estimated box holding [node], or [node] itself, when the
  /// estimates cannot end with [node] at or above the document y [y]: the
  /// last pass estimated only boxes that start below its reach, which is
  /// past [y], and nothing estimated or around [node] can pull it up.
  /// [DocumentArena.noNode] when only a layout can tell.
  int estimatedBelow(int node, double y) {
    if (isComplete || _mayRise || y > limit || node >= _capacity) {
      return DocumentArena.noNode;
    }
    final arena = engine.arena;
    var holder = DocumentArena.noNode;
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final style = engine.style(cursor);
      final moves =
          style.position != Kw.staticPosition ||
          style.hasTransform ||
          _isScrollFrame(cursor, style);
      if (moves) return DocumentArena.noNode;
      if (_deferred[cursor] != 0) holder = cursor;
      cursor = arena.flatParent(cursor);
    }
    return holder;
  }

  /// Whether the last pass gave [node] its exact place and size, the same a
  /// full layout gives. Inexact are boxes in or after an estimate, boxes
  /// placed by a flex, grid or table box that holds one, and out-of-flow
  /// boxes while anything is estimated.
  bool isExact(int node) {
    if (isComplete) return true;
    final arena = engine.arena;
    if (node >= _capacity) return false;
    // In an out-of-flow box, which lays its content out whole, a box is
    // exact when nothing between them holds an estimate and what places
    // the out-of-flow box is exact.
    var inside = node;
    while (inside != DocumentArena.noNode && arena.isElement(inside)) {
      final style = engine.style(inside);
      if (style.isOutOfFlow) return _exactInside(node, inside, style);
      inside = arena.flatParent(inside);
    }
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

  bool _exactInside(int node, int outOfFlow, ComputedStyle style) {
    final arena = engine.arena;
    var cursor = node;
    while (true) {
      if (_deferred[cursor] != 0 || _partial[cursor] != 0) return false;
      if (cursor == outOfFlow) break;
      cursor = arena.flatParent(cursor);
    }
    final container = _containingBlock(outOfFlow, style);
    if (container != DocumentArena.noNode) return isExact(container);
    if (!_needsStaticPosition(style)) return true;
    if (_staticPass[outOfFlow] != engine.pass) return false;
    return _ancestorsHold(arena.flatParent(outOfFlow));
  }

  /// Whether no estimate can move what [node] placed before the first
  /// estimate of the pass: it and every box above it is laid out, and each
  /// either holds no estimate or stacks its children in order.
  bool _ancestorsHold(int node) {
    final arena = engine.arena;
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final style = engine.style(cursor);
      if (_deferred[cursor] != 0 || style.isOutOfFlow) return false;
      final settled = _exactPass[cursor] == engine.pass;
      if (!settled && !_stacksInOrder(cursor, style)) return false;
      cursor = arena.flatParent(cursor);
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
    return passesOn || _flowLike[node] == _stacks || _isBlockFlow(node, style);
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
