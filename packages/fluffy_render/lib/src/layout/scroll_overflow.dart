import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';

/// Gathers the scrollable overflow of one box while its extents are
/// recorded: what it holds in flow, and the out-of-flow boxes whose
/// containing block is the box or lies inside it. An out-of-flow box adds to
/// the scrollable overflow of its containing block and of the boxes around
/// that, never of a box between it and its containing block, as in Chrome:
/// a box it leaves keeps how far it reaches in
/// `LayoutStore.escapingReach`, for the boxes above to pass on until its
/// containing block counts it. Every absolutely positioned box that leaves
/// a box goes to the same block, its nearest positioned ancestor, as every
/// fixed one goes to the nearest that holds fixed boxes, so the two kinds
/// are kept apart and no more.
final class ScrollOverflow {
  ScrollOverflow(this.engine);

  final LayoutEngine engine;

  var _node = DocumentArena.noNode;
  ComputedStyle? _style;

  /// The right and bottom edges of the scrollable overflow gathered so far,
  /// from the box's border box's top left.
  var right = 0.0;
  var bottom = 0.0;

  var _absoluteRight = double.negativeInfinity;
  var _absoluteBottom = double.negativeInfinity;
  var _fixedRight = double.negativeInfinity;
  var _fixedBottom = double.negativeInfinity;

  /// Whether the box is the containing block of the absolutely positioned
  /// and of the fixed boxes inside it: 0 not yet known, 1 yes, 2 no.
  var _placesAbsolute = 0;
  var _placesFixed = 0;

  /// Starts on [node], whose overflow reaches [right] and [bottom] before
  /// anything it holds is counted.
  void begin(int node, ComputedStyle style, double right, double bottom) {
    _node = node;
    _style = style;
    this.right = right;
    this.bottom = bottom;
    _absoluteRight = double.negativeInfinity;
    _absoluteBottom = double.negativeInfinity;
    _fixedRight = double.negativeInfinity;
    _fixedBottom = double.negativeInfinity;
    _placesAbsolute = 0;
    _placesFixed = 0;
  }

  /// Counts content reaching [toRight] and [toBottom]: lines, and the
  /// padding past what the box holds in flow.
  void add(double toRight, double toBottom) {
    right = math.max(right, toRight);
    bottom = math.max(bottom, toBottom);
  }

  /// Counts the in-flow [child], whose overflow extents reach [reachRight]
  /// and [reachBottom] in the box, and what leaves it.
  void addInFlow(
    int child,
    ComputedStyle style, {
    required double reachRight,
    required double reachBottom,
    required bool empty,
  }) {
    final escaping = engine.store.escapingReach;
    if (escaping.isEmpty) {
      if (empty) return;
      add(reachRight, reachBottom);
      return;
    }
    final reach = escaping[child];
    if (reach == null) {
      if (empty) return;
      add(reachRight, reachBottom);
      return;
    }
    if (!empty) _addHeld(child, style, reachRight, reachBottom);
    _pass(child, reach);
  }

  /// Counts the out-of-flow [child] of the box, whose overflow extents reach
  /// [reachRight] and [reachBottom] in it: for the box when it is placed
  /// against the box or a box inside it, else as leaving the box.
  void addOutOfFlow(
    int child,
    ComputedStyle style, {
    required double reachRight,
    required double reachBottom,
  }) {
    final fixed = style.position == Kw.fixed;
    final escaping = engine.store.escapingReach;
    final reach = switch (escaping.isEmpty) {
      true => null,
      false => escaping[child],
    };
    var heldRight = reachRight;
    var heldBottom = reachBottom;
    if (reach != null && !style.hasTransform) {
      heldRight = _heldRight(child, style);
      heldBottom = _heldBottom(child, style);
    }
    switch (_placedWithin(child, fixed: fixed)) {
      case true:
        add(heldRight, heldBottom);
      case false when fixed:
        _fixedRight = math.max(_fixedRight, heldRight);
        _fixedBottom = math.max(_fixedBottom, heldBottom);
      case false:
        _absoluteRight = math.max(_absoluteRight, heldRight);
        _absoluteBottom = math.max(_absoluteBottom, heldBottom);
    }
    if (reach != null) _pass(child, reach);
  }

  /// Stores the scrollable overflow of the box, and what leaves it.
  void finish() {
    final store = engine.store;
    final node = _node;
    store.contentRight[node] = right;
    store.contentBottom[node] = bottom;
    final leaves =
        _absoluteRight != double.negativeInfinity ||
        _fixedRight != double.negativeInfinity;
    if (leaves) {
      store.escapingReach[node] = (
        absoluteRight: _absoluteRight,
        absoluteBottom: _absoluteBottom,
        fixedRight: _fixedRight,
        fixedBottom: _fixedBottom,
      );
    } else if (store.escapingReach.isNotEmpty) {
      store.escapingReach.remove(node);
    }
    _style = null;
  }

  /// Counts [child] with what it holds that its own scrollable overflow
  /// counts, rather than everything that shows past it.
  void _addHeld(
    int child,
    ComputedStyle style,
    double reachRight,
    double reachBottom,
  ) {
    // A transformed box is the containing block of everything inside it.
    if (style.hasTransform) {
      add(reachRight, reachBottom);
      return;
    }
    add(_heldRight(child, style), _heldBottom(child, style));
  }

  double _heldRight(int child, ComputedStyle style) {
    final width = engine.width(child);
    final held = switch (style.clipsContent) {
      true => width,
      false => math.max(width, engine.store.contentRight[child]),
    };
    return engine.x(child) + engine.store.offsetX[child] + held;
  }

  double _heldBottom(int child, ComputedStyle style) {
    final height = engine.height(child);
    final held = switch (style.clipsContent) {
      true => height,
      false => math.max(height, engine.store.contentBottom[child]),
    };
    return engine.y(child) + engine.store.offsetY[child] + held;
  }

  /// Passes on what leaves [child]: counted when the box is its containing
  /// block, else leaving the box too.
  void _pass(
    int child,
    ({
      double absoluteRight,
      double absoluteBottom,
      double fixedRight,
      double fixedBottom,
    })
    reach,
  ) {
    final dx = engine.x(child) + engine.store.offsetX[child];
    final dy = engine.y(child) + engine.store.offsetY[child];
    if (reach.absoluteRight != double.negativeInfinity) {
      final toRight = dx + reach.absoluteRight;
      final toBottom = dy + reach.absoluteBottom;
      switch (_holdsAbsolute()) {
        case true:
          add(toRight, toBottom);
        case false:
          _absoluteRight = math.max(_absoluteRight, toRight);
          _absoluteBottom = math.max(_absoluteBottom, toBottom);
      }
    }
    if (reach.fixedRight != double.negativeInfinity) {
      final toRight = dx + reach.fixedRight;
      final toBottom = dy + reach.fixedBottom;
      switch (_holdsFixed()) {
        case true:
          add(toRight, toBottom);
        case false:
          _fixedRight = math.max(_fixedRight, toRight);
          _fixedBottom = math.max(_fixedBottom, toBottom);
      }
    }
  }

  bool _holdsAbsolute() {
    if (_placesAbsolute == 0) {
      final style = _style ?? engine.style(_node);
      _placesAbsolute = switch (_placesBoxes(_node, style, fixed: false)) {
        true => 1,
        false => 2,
      };
    }
    return _placesAbsolute == 1;
  }

  bool _holdsFixed() {
    if (_placesFixed == 0) {
      final style = _style ?? engine.style(_node);
      _placesFixed = switch (_placesBoxes(_node, style, fixed: true)) {
        true => 1,
        false => 2,
      };
    }
    return _placesFixed == 1;
  }

  /// Whether a box on the path from [child]'s parent up to the box is the
  /// containing block of [child]: an inline wrapper between them may be.
  bool _placedWithin(int child, {required bool fixed}) {
    final arena = engine.arena;
    var cursor = arena.flatParent(child);
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      if (cursor == _node) {
        return switch (fixed) {
          true => _holdsFixed(),
          false => _holdsAbsolute(),
        };
      }
      if (_placesBoxes(cursor, engine.style(cursor), fixed: fixed)) {
        return true;
      }
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  /// Whether [node] is the containing block of the absolutely positioned
  /// boxes inside it, or with [fixed] of the fixed ones: the root holds
  /// both.
  bool _placesBoxes(int node, ComputedStyle style, {required bool fixed}) {
    if (node == engine.rootElement()) return true;
    if (!fixed && style.position != Kw.staticPosition) return true;
    return engine.paintOrder.containsOutOfFlow(node, style);
  }
}
