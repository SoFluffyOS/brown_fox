import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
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
    final arena = engine.arena;
    final store = engine.store;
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

    double? edge(int prop, double basis) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      return style.lengthOf(prop, basis);
    }

    final left = edge(Prop.left, blockWidth);
    final right = edge(Prop.right, blockWidth);
    final top = edge(Prop.top, blockHeight);
    final bottom = edge(Prop.bottom, blockHeight);
    final metrics = BoxMetrics(style, blockWidth);
    final extra = metrics.extraWidth;

    double? forcedWidth;
    final widthKind = style.kindOf(Prop.width);
    final widthIsSet =
        widthKind == ValueKind.length || widthKind == ValueKind.keyword;
    if (!widthIsSet) {
      if (left != null && right != null) {
        forcedWidth = math.max(
          0.0,
          blockWidth - left - right - metrics.marginWidth,
        );
      }
    }
    double? forcedHeight;
    // A box with a ratio and a set width gets its height from the ratio and
    // is not stretched between its insets.
    final heightFromRatio =
        style.kindOf(Prop.width) == ValueKind.length &&
        engine.block.aspectRatio(style) != null;
    if (style.kindOf(Prop.height) != ValueKind.length && !heightFromRatio) {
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
          style.kindOf(Prop.width) == ValueKind.auto && forcedWidth == null,
      bfcRoot: true,
    );
    if (shrink) {
      engine.block.layout(
        node,
        blockWidth,
        containingHeight: blockHeight,
        bfcRoot: true,
      );
    }
    final width = engine.width(node);
    final height = engine.height(node);
    final marginLeft = store.marginLeft[node];
    final marginTop = _verticalMargin(
      metrics,
      top: top,
      bottom: bottom,
      room: blockHeight - height,
    );
    final parent = arena.flatParent(node);
    final (parentX, parentY) = _origin(parent);
    final staticX = parentX + store.staticX[node];
    final staticY = parentY + store.staticY[node];

    final absoluteX = switch ((left, right)) {
      (final value?, _) => containerX + paddingLeft + value + marginLeft,
      (null, final value?) =>
        containerX +
            paddingLeft +
            blockWidth -
            value -
            metrics.marginRight -
            width,
      _ => staticX + marginLeft,
    };
    final absoluteY = switch ((top, bottom)) {
      (final value?, _) => containerY + paddingTop + value + marginTop,
      (null, final value?) =>
        containerY +
            paddingTop +
            blockHeight -
            value -
            metrics.marginBottom -
            height,
      _ => staticY + marginTop,
    };
    engine.setPosition(node, absoluteX - parentX, absoluteY - parentY);
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    if (extra < 0) return;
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
