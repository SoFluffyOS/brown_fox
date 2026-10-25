import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/anchor_positioning.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';

/// Positions `absolute` and `fixed` boxes against their containing block:
/// the padding box of the nearest positioned ancestor, or the viewport.
final class AbsoluteLayouter {
  AbsoluteLayouter(this.engine);

  final LayoutEngine engine;

  /// Lays out every out-of-flow box under [root], parents before children,
  /// and returns those whose box or overflow moved, as the boxes holding
  /// them recorded their extents before.
  List<int> layoutAll(int root) {
    final queue = <(int, int)>[];
    _collect(root, root, queue);
    final moved = <int>[];
    for (final (node, container) in queue) {
      final before = _extent(node);
      _layout(node, container, root);
      if (_extent(node) != before) moved.add(node);
    }
    return moved;
  }

  (double, double, double, double) _extent(int node) {
    final store = engine.store;
    return (
      engine.x(node) + store.offsetX[node],
      engine.y(node) + store.offsetY[node],
      math.max(engine.width(node), store.overflowRight[node]),
      math.max(engine.height(node), store.overflowBottom[node]),
    );
  }

  void _collect(int node, int container, List<(int, int)> queue) {
    final arena = engine.arena;
    final hasPseudo = arena.pseudoNodes.isNotEmpty;
    if (hasPseudo) {
      final before = arena.pseudoOf(node, before: true);
      if (before != DocumentArena.noNode) _visit(before, container, queue);
    }
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      _visit(child, container, queue);
      child = arena.flatNextSibling(child);
    }
    if (!hasPseudo) return;
    final after = arena.pseudoOf(node, before: false);
    if (after != DocumentArena.noNode) _visit(after, container, queue);
  }

  void _visit(int child, int container, List<(int, int)> queue) {
    if (!engine.arena.isElement(child)) return;
    // An estimated box holds only out-of-flow boxes placed against it.
    if (engine.deferral.isDeferred(child)) return;
    final style = engine.style(child);
    if (style.isDisplayNone) return;
    final position = style.position;
    final isOutOfFlow = position == Kw.absolute || position == Kw.fixed;
    if (isOutOfFlow) {
      final home = switch (position == Kw.fixed) {
        true => engine.rootElement(),
        false => container,
      };
      queue.add((child, home));
    }
    final isContainer = position != Kw.staticPosition;
    _collect(child, switch (isContainer) {
      true => child,
      false => container,
    }, queue);
  }

  (double, double) _origin(int node) {
    var x = 0.0;
    var y = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      x += engine.x(cursor);
      y += engine.y(cursor);
      cursor = engine.arena.flatParent(cursor);
    }
    return (x, y);
  }

  void _layout(int node, int container, int root) {
    final style = engine.style(node);
    final isViewport = container == root;
    final containerStyle = engine.style(container);
    final containerMetrics = BoxMetrics(containerStyle, 0);
    final (containerX, containerY) = switch (isViewport) {
      true => (0.0, 0.0),
      false => _origin(container),
    };
    final paddingLeft = switch (isViewport) {
      true => 0.0,
      false => containerMetrics.borderLeft,
    };
    final paddingTop = switch (isViewport) {
      true => 0.0,
      false => containerMetrics.borderTop,
    };
    final blockWidth = switch (isViewport) {
      true => engine.viewportWidth,
      false =>
        engine.width(container) -
            containerMetrics.borderLeft -
            containerMetrics.borderRight,
    };
    final blockHeight = switch (isViewport) {
      true => engine.viewportHeight,
      false =>
        engine.height(container) -
            containerMetrics.borderTop -
            containerMetrics.borderBottom,
    };
    final frame = (
      x: containerX + paddingLeft,
      y: containerY + paddingTop,
      width: blockWidth,
      height: blockHeight,
    );
    if (AnchorPositioning.isAnchored(style)) {
      _layoutAnchored(node, container, root, style, frame);
      return;
    }

    double? edge(int prop, double basis) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      return style.lengthOf(prop, basis);
    }

    final metrics = BoxMetrics(style, blockWidth);
    _position(
      node,
      style,
      metrics,
      frame,
      left: edge(Prop.left, blockWidth),
      right: edge(Prop.right, blockWidth),
      top: edge(Prop.top, blockHeight),
      bottom: edge(Prop.bottom, blockHeight),
    );
    _finish(node, style, metrics);
  }

  /// Places [node] against its anchor: in its own position, or in the first
  /// of its fallbacks that keeps it inside its containing block, or in its
  /// own when none does.
  void _layoutAnchored(
    int node,
    int container,
    int root,
    ComputedStyle style,
    PlacementFrame frame,
  ) {
    // Boxes against the initial containing block may overflow down to the
    // end of the page before they count as overflowing.
    final bottom = switch (container == root && style.position != Kw.fixed) {
      true => math.max(frame.height, engine.height(root)),
      false => frame.height,
    };
    final limit = (
      left: frame.x,
      top: frame.y,
      right: frame.x + frame.width,
      bottom: frame.y + bottom,
    );
    AnchorPlan? first;
    BoxMetrics? firstMetrics;
    for (final plan in engine.anchors.plans(node, container, style, frame)) {
      final metrics = _metrics(style, plan);
      final placed = _place(node, style, metrics, plan);
      final fits =
          placed.left >= limit.left - _slack &&
          placed.top >= limit.top - _slack &&
          placed.right <= limit.right + _slack &&
          placed.bottom <= limit.bottom + _slack;
      if (first == null) {
        first = plan;
        firstMetrics = metrics;
      }
      if (fits) {
        _finish(node, style, metrics);
        return;
      }
    }
    final own = first;
    final ownMetrics = firstMetrics;
    if (own == null || ownMetrics == null) return;
    _place(node, style, ownMetrics, own);
    _finish(node, style, ownMetrics);
  }

  /// How far a box may poke out of its containing block and still fit, for
  /// rounding.
  static const double _slack = 0.5;

  BoxMetrics _metrics(ComputedStyle style, AnchorPlan plan) {
    final metrics = BoxMetrics(style, plan.frame.width);
    if (plan.marginTop case final value?) metrics.marginTop = value;
    if (plan.marginRight case final value?) metrics.marginRight = value;
    if (plan.marginBottom case final value?) metrics.marginBottom = value;
    if (plan.marginLeft case final value?) metrics.marginLeft = value;
    return metrics;
  }

  /// Lays out and places [node] by [plan], and returns its margin box in
  /// the coordinates positions are measured in.
  ui.Rect _place(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    AnchorPlan plan,
  ) {
    final (x, y) = _position(
      node,
      style,
      metrics,
      plan.frame,
      left: plan.left,
      right: plan.right,
      top: plan.top,
      bottom: plan.bottom,
      width: plan.width,
      height: plan.height,
      alignX: plan.alignX,
      alignY: plan.alignY,
    );
    return ui.Rect.fromLTRB(
      x - metrics.marginLeft,
      y - metrics.marginTop,
      x + engine.width(node) + metrics.marginRight,
      y + engine.height(node) + metrics.marginBottom,
    );
  }

  /// Lays out [node] in [frame] with the insets given, `null` for `auto`,
  /// and places it; returns its border box's corner in the coordinates
  /// positions are measured in. [width] and [height] are border-box sizes
  /// set from outside; [alignX] and [alignY] align the box in a
  /// `position-area` instead of the insets placing it.
  (double, double) _position(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    PlacementFrame frame, {
    required double? left,
    required double? right,
    required double? top,
    required double? bottom,
    double? width,
    double? height,
    AreaAlignment? alignX,
    AreaAlignment? alignY,
  }) {
    final arena = engine.arena;
    final store = engine.store;
    final blockWidth = frame.width;
    final blockHeight = frame.height;

    double? forcedWidth = width;
    final widthKind = style.kindOf(Prop.width);
    final widthIsSet =
        widthKind == ValueKind.length || widthKind == ValueKind.keyword;
    final inArea = alignX != null;
    if (!widthIsSet && forcedWidth == null && !inArea) {
      if (left != null && right != null) {
        forcedWidth = math.max(
          0.0,
          blockWidth - left - right - metrics.marginWidth,
        );
      }
    }
    double? forcedHeight = height;
    // A box with a ratio and a set width gets its height from the ratio and
    // is not stretched between its insets.
    final heightFromRatio =
        style.kindOf(Prop.width) == ValueKind.length &&
        engine.block.aspectRatio(style) != null;
    final stretchesHeight =
        style.kindOf(Prop.height) != ValueKind.length &&
        !heightFromRatio &&
        forcedHeight == null &&
        alignY == null;
    if (stretchesHeight) {
      if (top != null && bottom != null) {
        forcedHeight = math.max(
          0.0,
          blockHeight - top - bottom - metrics.marginHeight,
        );
      }
    }
    final shrink =
        forcedWidth == null &&
        !widthIsSet &&
        style.kindOf(Prop.width) != ValueKind.auto;
    engine.block.layout(
      node,
      blockWidth,
      forcedWidth: forcedWidth,
      forcedHeight: forcedHeight,
      containingHeight: blockHeight,
      shrinkToFit:
          (style.kindOf(Prop.width) == ValueKind.auto ||
              (inArea && !widthIsSet)) &&
          forcedWidth == null,
      bfcRoot: true,
    );
    if (shrink && !inArea) {
      engine.block.layout(
        node,
        blockWidth,
        containingHeight: blockHeight,
        bfcRoot: true,
      );
    }
    final boxWidth = engine.width(node);
    final boxHeight = engine.height(node);
    final marginLeft = switch (inArea) {
      true => metrics.marginLeft,
      false => store.marginLeft[node],
    };
    final marginTop = _verticalMargin(
      metrics,
      top: top,
      bottom: bottom,
      room: blockHeight - boxHeight,
    );
    final parent = arena.flatParent(node);
    final (parentX, parentY) = _origin(parent);
    final staticX = parentX + store.staticX[node];
    final staticY = parentY + store.staticY[node];

    final absoluteX = switch ((alignX, left, right)) {
      (final align?, _, _) => _aligned(
        frame.x,
        left ?? 0,
        blockWidth - (right ?? 0),
        marginLeft,
        metrics.marginRight,
        boxWidth,
        align,
      ),
      (null, final value?, _) => frame.x + value + marginLeft,
      (null, null, final value?) =>
        frame.x + blockWidth - value - metrics.marginRight - boxWidth,
      _ => staticX + marginLeft,
    };
    final absoluteY = switch ((alignY, top, bottom)) {
      (final align?, _, _) => _aligned(
        frame.y,
        top ?? 0,
        blockHeight - (bottom ?? 0),
        metrics.marginTop,
        metrics.marginBottom,
        boxHeight,
        align,
      ),
      (null, final value?, _) => frame.y + value + marginTop,
      (null, null, final value?) =>
        frame.y + blockHeight - value - metrics.marginBottom - boxHeight,
      _ => staticY + marginTop,
    };
    engine.setPosition(node, absoluteX - parentX, absoluteY - parentY);
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    return (absoluteX, absoluteY);
  }

  /// Where a box [size] long starts in a `position-area` from [start] to
  /// [end] of [origin]'s frame, its margins around it, by [align].
  static double _aligned(
    double origin,
    double start,
    double end,
    double marginStart,
    double marginEnd,
    double size,
    AreaAlignment align,
  ) => switch (align) {
    AlignFraction(:final fraction) =>
      origin +
          start +
          marginStart +
          (end - start - marginStart - marginEnd - size) * fraction,
    AlignCentreOn(:final position) => origin + position - size / 2,
  };

  /// Records what holds [node] now that it is placed: its ancestors'
  /// overflow, or for a fixed box the flags that keep it painted.
  void _finish(int node, ComputedStyle style, BoxMetrics metrics) {
    if (metrics.extraWidth < 0) return;
    switch (style.position == Kw.fixed) {
      case true:
        _markEscapes(node);
      case false:
        _extendAncestors(node);
    }
  }

  /// The top margin of an out-of-flow box: automatic margins share the room
  /// left between the two insets, and are zero when only one inset is set.
  double _verticalMargin(
    BoxMetrics metrics, {
    required double? top,
    required double? bottom,
    required double room,
  }) {
    if (!metrics.autoMarginTop) return metrics.marginTop;
    if (top == null || bottom == null) return 0;
    final fixedBottom = switch (metrics.autoMarginBottom) {
      true => 0.0,
      false => metrics.marginBottom,
    };
    final spare = math.max(0.0, room - top - bottom - fixedBottom);
    return switch (metrics.autoMarginBottom) {
      true => spare / 2,
      false => spare,
    };
  }

  /// Grows the overflow extents of the ancestors of [node] to include it,
  /// stopping at a box that clips its content.
  void _extendAncestors(int node) {
    final store = engine.store;
    var right =
        engine.x(node) +
        math.max(engine.width(node), store.overflowRight[node]);
    var bottom =
        engine.y(node) +
        math.max(engine.height(node), store.overflowBottom[node]);
    final style = engine.style(node);
    final tiny = engine.width(node) <= 1 && engine.height(node) <= 1;
    var escapes =
        store.escapes[node] & ~LayoutStore.escapesUnordered != 0 ||
        style.hasTransform ||
        (!tiny && engine.y(node) < 0);
    var top = engine.y(node);
    var bits = LayoutStore.escapesCull;
    var cursor = engine.arena.flatParent(node);
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      if (engine.style(cursor).clipsContent) return;
      if (escapes) store.escapes[cursor] |= bits;
      bits = LayoutStore.escapesCull | LayoutStore.escapesSkip;
      top += engine.y(cursor) + store.offsetY[cursor];
      escapes = escapes || (!tiny && top < 0);
      store.overflowRight[cursor] = math.max(
        store.overflowRight[cursor],
        right,
      );
      store.overflowBottom[cursor] = math.max(
        store.overflowBottom[cursor],
        bottom,
      );
      right += engine.x(cursor) + store.offsetX[cursor];
      bottom += engine.y(cursor) + store.offsetY[cursor];
      cursor = engine.arena.flatParent(cursor);
    }
  }

  /// Flags the ancestors of [node] so culling walks into them: a fixed box
  /// is placed against the viewport, wherever its parents are.
  void _markEscapes(int node) {
    var bits = LayoutStore.escapesCull;
    var cursor = engine.arena.flatParent(node);
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      engine.store.escapes[cursor] |= bits;
      bits = LayoutStore.escapesCull | LayoutStore.escapesSkip;
      cursor = engine.arena.flatParent(cursor);
    }
  }
}
