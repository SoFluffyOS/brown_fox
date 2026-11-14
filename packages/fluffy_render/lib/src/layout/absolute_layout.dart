import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/anchor_positioning.dart';
import 'package:fluffy_render/src/layout/anchor_scroll.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/broken_alt.dart';
import 'package:fluffy_render/src/layout/client_rects.dart';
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
    final layer = engine.arena.topLayer;
    _collect(root, root, engine.rootElement(), queue);
    // The top layer is the last thing the page lays out, so a box in it can
    // be placed against any anchor that is not in it.
    if (layer.isNotEmpty) _topLayerLast(queue, layer);
    final moved = <int>[];
    for (final (node, container) in queue) {
      final before = _extent(node);
      _layout(node, container, root);
      if (_extent(node) != before) moved.add(node);
    }
    return moved;
  }

  /// Moves the boxes of the top layer, and the boxes placed against them, to
  /// the end of [queue], in the order the layer holds them.
  void _topLayerLast(List<(int, int)> queue, TopLayer layer) {
    final arena = engine.arena;
    int owner(int node) {
      var cursor = node;
      while (cursor != DocumentArena.noNode) {
        if (layer.contains(cursor)) return cursor;
        cursor = arena.flatParent(cursor);
      }
      return DocumentArena.noNode;
    }

    final kept = <(int, int)>[];
    final groups = <int, List<(int, int)>>{};
    for (final entry in queue) {
      final top = owner(entry.$1);
      if (top == DocumentArena.noNode) {
        kept.add(entry);
        continue;
      }
      (groups[top] ??= []).add(entry);
    }
    queue.clear();
    queue.addAll(kept);
    for (var index = 0; index < layer.length; index++) {
      if (groups[layer.nodeAt(index)] case final group?) queue.addAll(group);
    }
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

  /// Queues the out-of-flow boxes under [node] with what each is placed
  /// against: an absolute one [container], a fixed one [fixedContainer].
  void _collect(
    int node,
    int container,
    int fixedContainer,
    List<(int, int)> queue,
  ) {
    final arena = engine.arena;
    final hasPseudo = arena.pseudoNodes.isNotEmpty;
    if (hasPseudo) {
      final before = arena.pseudoOf(node, before: true);
      if (before != DocumentArena.noNode) {
        _visit(before, container, fixedContainer, queue);
      }
    }
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      _visit(child, container, fixedContainer, queue);
      child = arena.flatNextSibling(child);
    }
    if (!hasPseudo) return;
    final after = arena.pseudoOf(node, before: false);
    if (after != DocumentArena.noNode) {
      _visit(after, container, fixedContainer, queue);
    }
  }

  void _visit(
    int child,
    int container,
    int fixedContainer,
    List<(int, int)> queue,
  ) {
    if (!engine.arena.isElement(child)) return;
    // An estimated box holds only out-of-flow boxes placed against it.
    if (engine.deferral.isDeferred(child)) return;
    // What neither is nor holds an out-of-flow box is passed by before its
    // style is looked up: most of the children along the walk.
    if (!engine.deferral.holdsOutOfFlow(child)) return;
    final style = engine.style(child);
    if (style.isDisplayNone) return;
    final position = style.position;
    final isOutOfFlow = position == Kw.absolute || position == Kw.fixed;
    if (isOutOfFlow) {
      // An element of the top layer is placed against the viewport whatever
      // is positioned around it.
      final atTop =
          engine.arena.topLayer.isNotEmpty &&
          engine.arena.topLayer.contains(child);
      final home = switch ((atTop, position == Kw.fixed)) {
        (true, _) => engine.rootElement(),
        (false, true) => fixedContainer,
        (false, false) => container,
      };
      queue.add((child, home));
    }
    // A transformed or filtered box holds the fixed boxes inside it too.
    final holdsAll = engine.paintOrder.containsOutOfFlow(child, style);
    final isContainer = position != Kw.staticPosition || holdsAll;
    _collect(
      child,
      switch (isContainer) {
        true => child,
        false => container,
      },
      switch (holdsAll) {
        true => child,
        false => fixedContainer,
      },
      queue,
    );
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
    final style = engine.cascadedStyle(node);
    final isViewport = container == root;
    // The content of the root of a turned flow is laid out turned: its
    // containing block is as wide as the box is tall, and as tall as it is
    // wide, with the sides it reads turned.
    final turnedRoot =
        !isViewport &&
        engine.writing.inUse &&
        engine.writing.isRoot(container) &&
        engine.writing.laysOutTurned(container);
    final containerStyle = switch (turnedRoot) {
      true => engine.writing.innerStyle(container),
      false => engine.style(container),
    };
    final containerMetrics = BoxMetrics(containerStyle, 0, engine.units);
    final containerWidth = switch (turnedRoot) {
      true => engine.height(container),
      false => engine.width(container),
    };
    final containerHeight = switch (turnedRoot) {
      true => engine.width(container),
      false => engine.height(container),
    };
    final (containerX, containerY) = switch (isViewport) {
      true => (0.0, 0.0),
      false => _origin(container),
    };
    final paddingLeft = switch (isViewport) {
      true => 0.0,
      false => containerMetrics.borderLeft,
    };
    // A fieldset's content box, which holds its padding, starts below the
    // room its legend takes past the border, as Chrome's anonymous content
    // box of a fieldset does, and that box is the containing block.
    final store = engine.store;
    final legendRoom = switch (isViewport ||
        turnedRoot ||
        store.legendBands.isEmpty) {
      true => 0.0,
      false => store.legendBands[container]?.$4 ?? 0.0,
    };
    final paddingTop = switch (isViewport) {
      true => 0.0,
      false => containerMetrics.borderTop + legendRoom,
    };
    final blockWidth = switch (isViewport) {
      true => engine.viewWidth,
      false =>
        containerWidth -
            containerMetrics.borderLeft -
            containerMetrics.borderRight,
    };
    final blockHeight = switch (isViewport) {
      true => engine.viewportHeight,
      false => math.max(
        0.0,
        containerHeight -
            containerMetrics.borderTop -
            containerMetrics.borderBottom -
            legendRoom,
      ),
    };
    final paddingFrame = (
      x: containerX + paddingLeft,
      y: containerY + paddingTop,
      width: blockWidth,
      height: blockHeight,
    );
    // An inline box holds it in the padding box its fragments make; a grid
    // container in the grid area its lines give.
    final frame = switch (isViewport || turnedRoot) {
      true => paddingFrame,
      false =>
        _inlineFrame(container, containerStyle) ??
            _gridArea(container, containerStyle, style, paddingFrame),
    };
    if (AnchorPositioning.isAnchored(style)) {
      _layoutAnchored(node, container, root, style, frame);
      return;
    }
    if (engine.anchoredStyles.isNotEmpty) {
      engine.anchoredStyles.remove(node);
      engine.anchors.lastFitting.remove(node);
      engine.anchorScrolls.forget(node);
    }

    double? edge(int prop, double basis) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      return style.lengthOf(prop, basis);
    }

    final metrics = BoxMetrics(style, frame.width, engine.units);
    _position(
      node,
      style,
      metrics,
      frame,
      left: edge(Prop.left, frame.width),
      right: edge(Prop.right, frame.width),
      top: edge(Prop.top, frame.height),
      bottom: edge(Prop.bottom, frame.height),
      blockReadsRight: containerStyle.keywordOf(Prop.direction) == Kw.rtl,
      container: container,
    );
    _finish(node, style, metrics);
  }

  /// The padding box of the inline box [container] of [style], as Chrome
  /// places a box against one: from the start of its first fragment to the
  /// end of its last, no less than empty; `null` when [container] is no
  /// inline box laid out in lines. Its fragments are carried back from the
  /// document by a move alone, so only for an inline in the page's own
  /// frame, outside every orthogonal flow.
  PlacementFrame? _inlineFrame(int container, ComputedStyle style) {
    if (style.display != Kw.inline) return null;
    if (!engine.writing.inPageFrame(container)) return null;
    final arena = engine.arena;
    var block = arena.flatParent(container);
    while (block != DocumentArena.noNode && engine.store.runs[block] == null) {
      block = arena.flatParent(block);
    }
    if (block == DocumentArena.noNode) return null;
    final boxes = ClientRects(engine).inlineBoxes(container);
    if (boxes == null || boxes.isEmpty) return null;
    // The boxes are in the document, where the lines' block has moved by
    // the offsets and scrolls around it and by its own scroll: they are
    // carried back to where layout placed that block.
    final corner = engine
        .rectInDocument(block, ui.Rect.zero, inContent: true)
        .topLeft;
    final scroll = switch (engine.scrollOffsets.containsKey(block)) {
      true => engine.scrollOf(block),
      false => ui.Offset.zero,
    };
    final (blockX, blockY) = _origin(block);
    final dx = blockX - corner.dx + scroll.dx;
    final dy = blockY - corner.dy + scroll.dy;
    final metrics = BoxMetrics(style, 0, engine.units);
    final first = boxes.first;
    final last = boxes.last;
    final top = first.top + metrics.borderTop;
    final bottom = math.max(top, last.bottom - metrics.borderBottom);
    // The first fragment holds the start of the box: its left side where it
    // reads from the left, its right side where it reads from the right.
    final (left, right) = switch (style.keywordOf(Prop.direction) == Kw.rtl) {
      true => (
        math.min(
          first.right - metrics.borderRight,
          last.left + metrics.borderLeft,
        ),
        first.right - metrics.borderRight,
      ),
      false => (
        first.left + metrics.borderLeft,
        math.max(
          first.left + metrics.borderLeft,
          last.right - metrics.borderRight,
        ),
      ),
    };
    return (
      x: left + dx,
      y: top + dy,
      width: right - left,
      height: bottom - top,
    );
  }

  /// The part of [frame], the padding box of the grid container
  /// [container], that the grid area of the out-of-flow box of [style]
  /// covers: from the lines it names, an auto line at the padding edge, as
  /// Chrome places it; [frame] itself when [container] is no grid.
  PlacementFrame _gridArea(
    int container,
    ComputedStyle containerStyle,
    ComputedStyle style,
    PlacementFrame frame,
  ) {
    final display = containerStyle.display;
    if (display != Kw.grid && display != Kw.inlineGrid) return frame;
    final tracks = engine.store.gridTracks[container];
    final columns = engine.grid.outOfFlowLines(
      container,
      style,
      isColumn: true,
    );
    final rows = engine.grid.outOfFlowLines(container, style, isColumn: false);
    if (tracks == null || columns == null || rows == null) return frame;
    final box = BoxMetrics(
      containerStyle,
      engine.width(container),
      engine.units,
    );
    // Where a line stands from the start of the content box.
    double? at(List<double> starts, List<double> sizes, int? line, bool start) {
      if (line == null || sizes.length < starts.length) return null;
      // With no tracks, the first line still stands at the content edge.
      if (starts.isEmpty) {
        return switch (line) {
          0 => 0.0,
          _ => null,
        };
      }
      final count = starts.length;
      if (start && line < count) return starts[line];
      if (line == 0) return starts.first;
      return starts[line - 1] + sizes[line - 1];
    }

    final (columnFrom, columnTo) = columns;
    final (rowFrom, rowTo) = rows;
    final from = at(tracks.columnPositions, tracks.columns, columnFrom, true);
    final to = at(tracks.columnPositions, tracks.columns, columnTo, false);
    final top = at(tracks.rowPositions, tracks.rows, rowFrom, true);
    final bottom = at(tracks.rowPositions, tracks.rows, rowTo, false);
    final contentLeft = frame.x + box.paddingLeft;
    final contentRight = frame.x + frame.width - box.paddingRight;
    final contentTop = frame.y + box.paddingTop;
    final rightToLeft = containerStyle.keywordOf(Prop.direction) == Kw.rtl;
    final (left, right) = switch (rightToLeft) {
      true => (
        switch (to) {
          final end? => contentRight - end,
          null => frame.x,
        },
        switch (from) {
          final start? => contentRight - start,
          null => frame.x + frame.width,
        },
      ),
      false => (
        switch (from) {
          final start? => contentLeft + start,
          null => frame.x,
        },
        switch (to) {
          final end? => contentLeft + end,
          null => frame.x + frame.width,
        },
      ),
    };
    final y0 = switch (top) {
      final start? => contentTop + start,
      null => frame.y,
    };
    final y1 = switch (bottom) {
      final end? => contentTop + end,
      null => frame.y + frame.height,
    };
    return (
      x: left,
      y: y0,
      width: math.max(0.0, right - left),
      height: math.max(0.0, y1 - y0),
    );
  }

  /// Places [node] against its anchor: in the first of the positions it
  /// tries that keeps it inside the room its insets leave, or in the first
  /// when none does.
  void _layoutAnchored(
    int node,
    int container,
    int root,
    ComputedStyle style,
    PlacementFrame frame,
  ) {
    // Boxes against the initial containing block may overflow down to the
    // end of the page before they count as overflowing.
    final pageBottom = switch (container == root &&
        style.position != Kw.fixed) {
      true => frame.y + math.max(frame.height, engine.height(root)),
      false => frame.y + frame.height,
    };
    final plans = engine.anchors.plans(node, container, style, frame);
    final styleId = engine.arena.styleId[node];
    final lastFit = switch (engine.anchors.lastFitting[node]) {
      (final id, final index) when id == styleId => index,
      _ => -1,
    };
    final tried = switch (plans.length > 1) {
      true => [
        ...plans.where((plan) => plan.optionIndex == lastFit),
        ...plans.where((plan) => plan.optionIndex != lastFit),
      ],
      false => plans,
    };
    for (final plan in tried) {
      final placed = _place(node, plan);
      final room = _room(plan, pageBottom);
      final fits =
          placed.left >= room.left - _slack &&
          placed.top >= room.top - _slack &&
          placed.right <= room.right + _slack &&
          placed.bottom <= room.bottom + _slack;
      if (fits || plans.length == 1) {
        if (fits) {
          engine.anchors.lastFitting[node] = (styleId, plan.optionIndex);
        }
        _finish(
          node,
          style,
          BoxMetrics(plan.style, plan.frame.width, engine.units),
        );
        _follow(node, container, style, plan, plans, overflows: !fits);
        return;
      }
    }
    engine.anchors.lastFitting.remove(node);
    final own = plans.first;
    _place(node, own);
    _finish(node, style, BoxMetrics(own.style, own.frame.width, engine.units));
    _follow(node, container, style, own, plans, overflows: true);
  }

  /// Records how [node], placed by [plan], follows its anchor through the
  /// scroll boxes between them, and whether `position-visibility` hides
  /// it: when it [overflows] with `no-overflow`, or while its anchor is
  /// scrolled out of view with `anchors-visible`, the initial value.
  void _follow(
    int node,
    int container,
    ComputedStyle style,
    AnchorPlan plan,
    List<AnchorPlan> plans, {
    required bool overflows,
  }) {
    final scrolls = engine.anchorScrolls;
    final visibility = engine.anchors.visibility(style);
    final hide = overflows && visibility.noOverflow;
    final anchor = plan.anchor;
    final follows = plan.followsX || plan.followsY;
    final scrollers = switch (anchor) {
      final found? when follows => scrolls.scrollersBetween(found, container),
      _ => const <int>[],
    };
    // A fixed box that scrolls with the page may need another position
    // when the view has moved.
    final choosesByView =
        plan.scrollsWithPage && (plans.length > 1 || visibility.noOverflow);
    if (anchor == null || scrollers.isEmpty) {
      scrolls.record(node, null, hide: hide);
      if (choosesByView) scrolls.followPage(node);
      return;
    }
    final scrolled = scrolls.scrolled(scrollers);
    scrolls.record(
      node,
      AnchorScrollLink(
        anchor: anchor,
        scrollers: scrollers,
        followsX: plan.followsX,
        followsY: plan.followsY,
        scrolledX: scrolled.dx,
        scrolledY: scrolled.dy,
        relayout: plans.length > 1 || visibility.noOverflow,
        hidesWithAnchor: visibility.anchorsVisible,
      ),
      hide: hide,
    );
    if (choosesByView) scrolls.followPage(node);
  }

  /// The room [plan] leaves its box: its frame less the insets, reaching
  /// down to [pageBottom] in the initial containing block when the bottom
  /// inset is auto.
  ui.Rect _room(AnchorPlan plan, double pageBottom) {
    final frame = plan.frame;
    final bottom = switch (plan.inset(Prop.bottom)) {
      final inset? => frame.y + frame.height - inset,
      null => math.max(frame.y + frame.height, pageBottom),
    };
    return ui.Rect.fromLTRB(
      frame.x + (plan.inset(Prop.left) ?? 0),
      frame.y + (plan.inset(Prop.top) ?? 0),
      frame.x + frame.width - (plan.inset(Prop.right) ?? 0),
      bottom,
    );
  }

  /// How far a box may poke out of its containing block and still fit, for
  /// rounding.
  static const double _slack = 0.5;

  /// Lays out and places [node] by [plan], and returns its margin box in
  /// the coordinates positions are measured in.
  ui.Rect _place(int node, AnchorPlan plan) {
    final style = plan.style;
    engine.anchoredStyles[node] = (engine.arena.styleId[node], style);
    // The box's own style is the same; what it is laid out with is not.
    engine.store.cacheFlags[node] = 0;
    final metrics = BoxMetrics(style, plan.frame.width, engine.units);
    final (x, y) = _position(
      node,
      style,
      metrics,
      plan.frame,
      left: plan.inset(Prop.left),
      right: plan.inset(Prop.right),
      top: plan.inset(Prop.top),
      bottom: plan.inset(Prop.bottom),
      alignX: plan.alignX,
      alignY: plan.alignY,
      inArea: plan.inArea,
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
  /// positions are measured in. [alignX] and [alignY] align the box in
  /// the room its insets leave instead of the insets placing it, as in a
  /// `position-area` ([inArea]) or for `anchor-center`.
  (double, double) _position(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    PlacementFrame frame, {
    required double? left,
    required double? right,
    required double? top,
    required double? bottom,
    AreaAlignment? alignX,
    AreaAlignment? alignY,
    bool inArea = false,
    bool blockReadsRight = false,
    int container = DocumentArena.noNode,
  }) {
    final arena = engine.arena;
    final store = engine.store;
    final blockWidth = frame.width;
    final blockHeight = frame.height;

    final insetOnBothAxes =
        (left != null || right != null) && (top != null || bottom != null);
    final picture =
        insetOnBothAxes &&
        alignX == null &&
        alignY == null &&
        _isPicture(node, style);
    if (picture) {
      return _positionPicture(
        node,
        style,
        metrics,
        frame,
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        container: container,
      );
    }
    double? forcedWidth;
    final widthKind = style.kindOf(Prop.width);
    final widthIsSet =
        widthKind == ValueKind.length || widthKind == ValueKind.keyword;
    final aligned = alignX != null;
    if (!widthIsSet && !aligned) {
      if (left != null && right != null) {
        // Stretched between its insets, then held within its min-width and
        // max-width.
        forcedWidth = BoxMetrics.clampWidth(
          style,
          math.max(0.0, blockWidth - left - right - metrics.marginWidth),
          blockWidth,
          engine.units,
        );
      }
    }
    double? forcedHeight;
    // A box with a ratio and a set width gets its height from the ratio and
    // is not stretched between its insets.
    final heightFromRatio =
        style.kindOf(Prop.width) == ValueKind.length &&
        engine.block.aspectRatio(style) != null;
    // A table is as tall as its rows and captions, never stretched between
    // its insets, as in Chrome.
    final isTable =
        style.display == Kw.table || style.display == Kw.inlineTable;
    final stretchesHeight =
        !isTable &&
        style.kindOf(Prop.height) != ValueKind.length &&
        style.kindOf(Prop.height) != ValueKind.keyword &&
        !heightFromRatio &&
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
    // A box sized to its content gets the room its insets leave; with
    // neither horizontal inset it stands at its static position, so the
    // room before that is not its own, as Chrome sizes it.
    final insetWidth = switch (aligned || inArea) {
      true => 0.0,
      false when left == null && right == null => _staticLeft(node, frame.x),
      false => (left ?? 0) + (right ?? 0),
    };
    engine.block.layout(
      node,
      blockWidth,
      forcedWidth: forcedWidth,
      forcedHeight: forcedHeight,
      containingHeight: blockHeight,
      shrinkToFit:
          (style.kindOf(Prop.width) == ValueKind.auto ||
              (aligned && !widthIsSet)) &&
          forcedWidth == null,
      bfcRoot: true,
      insetWidth: insetWidth,
    );
    if (shrink && !aligned) {
      engine.block.layout(
        node,
        blockWidth,
        containingHeight: blockHeight,
        bfcRoot: true,
        insetWidth: insetWidth,
      );
    }
    final boxWidth = engine.width(node);
    final boxHeight = engine.height(node);
    final marginLeft = switch (inArea || aligned) {
      true => metrics.marginLeft,
      false => _horizontalMargin(
        node,
        style,
        metrics,
        left: left,
        right: right,
        room: blockWidth - boxWidth,
      ),
    };
    final usedMarginRight = switch (inArea || aligned) {
      true => metrics.marginRight,
      false => store.marginRight[node],
    };
    final marginTop = _verticalMargin(
      metrics,
      top: top,
      bottom: bottom,
      room: blockHeight - boxHeight,
    );
    final parent = arena.flatParent(node);
    final (parentX, parentY) = _origin(parent);
    // Where the box would stand in its parent's flow: against the right edge
    // of the content where lines read from the right.
    final parentStyle = switch (parent == DocumentArena.noNode) {
      true => null,
      false => engine.style(parent),
    };
    final fromRight = parentStyle?.keywordOf(Prop.direction) == Kw.rtl;
    final outerWidth = boxWidth + marginLeft + metrics.marginRight;
    final outerHeight = boxHeight + marginTop + metrics.marginBottom;
    final flexStatic = switch (parentStyle) {
      final style? =>
        _flexStatic(
              parent,
              style,
              engine.style(node),
              outerWidth,
              outerHeight,
              fromRight: fromRight,
            ) ??
            _gridStatic(
              parent,
              style,
              engine.style(node),
              outerWidth,
              outerHeight,
              switch (parent == container) {
                true => (
                  x: frame.x - parentX,
                  y: frame.y - parentY,
                  width: frame.width,
                  height: frame.height,
                ),
                false => null,
              },
            ),
      null => null,
    };
    if (flexStatic case (final flexX, final flexY)) {
      store.staticX[node] = flexX;
      store.staticY[node] = flexY;
    }
    // A box met in the text of a line stands where that line puts it,
    // measured from the line's block.
    final lineBlock = store.staticLine[node] - 1;
    final (lineX, lineY) = switch (lineBlock >= 0) {
      true => _origin(lineBlock),
      false => (0.0, 0.0),
    };
    final staticX = switch ((fromRight, parentStyle)) {
      _ when lineBlock >= 0 =>
        lineX +
            store.staticX[node] -
            switch (store.staticReadsRight[node] == 1) {
              true => boxWidth + metrics.marginRight + marginLeft,
              false => 0,
            },
      _ when flexStatic != null => parentX + store.staticX[node],
      (true, final style?) =>
        parentX +
            engine.width(parent) -
            BoxMetrics(style, engine.width(parent), engine.units).paddingRight -
            BoxMetrics(style, engine.width(parent), engine.units).borderRight -
            boxWidth -
            metrics.marginRight -
            marginLeft,
      _ => parentX + store.staticX[node],
    };
    final staticY = switch (lineBlock >= 0) {
      true => lineY + store.staticY[node],
      false => parentY + store.staticY[node],
    };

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
      // Where the containing block reads from the right, its left inset
      // gives way when both are set.
      (null, _, final value?) when blockReadsRight || left == null =>
        frame.x + blockWidth - value - usedMarginRight - boxWidth,
      (null, final value?, _) => frame.x + value + marginLeft,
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
    // A fixed box is placed against its containing block alone: the
    // relative offsets of the positioned boxes it skips, which every reader
    // adds up the chain, are taken back along an axis it has an inset on.
    // At its static position it stands where they moved its flow.
    final (skippedX, skippedY) = switch (style.position == Kw.fixed) {
      true => _skippedOffsets(parent, container),
      false => (0.0, 0.0),
    };
    final placedX = switch (alignX != null ||
        inArea ||
        left != null ||
        right != null) {
      true => absoluteX - skippedX,
      false => absoluteX,
    };
    final placedY = switch (alignY != null ||
        inArea ||
        top != null ||
        bottom != null) {
      true => absoluteY - skippedY,
      false => absoluteY,
    };
    engine.setPosition(node, placedX - parentX, placedY - parentY);
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    return (absoluteX, absoluteY);
  }

  /// The relative offsets of [from] and the boxes above it, up to but not
  /// including [container].
  (double, double) _skippedOffsets(int from, int container) {
    final arena = engine.arena;
    final store = engine.store;
    var x = 0.0;
    var y = 0.0;
    var cursor = from;
    while (cursor != DocumentArena.noNode &&
        cursor != container &&
        arena.isElement(cursor)) {
      x += store.offsetX[cursor];
      y += store.offsetY[cursor];
      cursor = arena.flatParent(cursor);
    }
    return (x, y);
  }

  /// How far right of [frameX] the static position of [node] stands where
  /// lines read from the left, before its own size is known: 0 where they
  /// read from the right or its parent is a flex or grid container, which
  /// place it by their own alignment.
  double _staticLeft(int node, double frameX) {
    final arena = engine.arena;
    final store = engine.store;
    final parent = arena.flatParent(node);
    if (parent == DocumentArena.noNode || !arena.isElement(parent)) return 0;
    final parentStyle = engine.style(parent);
    if (parentStyle.keywordOf(Prop.direction) == Kw.rtl) return 0;
    switch (parentStyle.display) {
      case Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid:
        return 0;
    }
    final lineBlock = store.staticLine[node] - 1;
    final originX = switch (lineBlock >= 0) {
      true => _origin(lineBlock).$1,
      false => _origin(parent).$1,
    };
    if (lineBlock >= 0 && store.staticReadsRight[node] == 1) return 0;
    return math.max(0.0, originX + store.staticX[node] - frameX);
  }

  /// Whether [node] is a picture, a replaced element whose size its content
  /// gives: an image, an svg, a canvas, a video or a frame. Form controls
  /// size like other boxes between their insets.
  bool _isPicture(int node, ComputedStyle style) {
    final tag = engine.arena.tagAtom[node];
    final pictureTag =
        tag == Atoms.img ||
        switch (engine.arena.atoms.resolve(tag)) {
          'svg' ||
          'canvas' ||
          'video' ||
          'iframe' ||
          'embed' ||
          'object' => true,
          _ => false,
        };
    if (!pictureTag) return false;
    // A picture that did not load has no size of its own to keep: held
    // between the insets of both axes it fills them, as Chrome lays out its
    // fallback box.
    final broken =
        tag == Atoms.img &&
        engine.replaced.isBroken(node) &&
        !style.isAuto(Prop.left) &&
        !style.isAuto(Prop.right) &&
        !style.isAuto(Prop.top) &&
        !style.isAuto(Prop.bottom) &&
        style.isAuto(Prop.width) &&
        style.isAuto(Prop.height) &&
        !BrokenAlt.givesSize(
          engine.arena,
          node,
          Atoms.width,
          style: style,
        ) &&
        !BrokenAlt.givesSize(
          engine.arena,
          node,
          Atoms.height,
          style: style,
        );
    if (broken) return false;
    return engine.measureReplaced(node, style) != null;
  }

  /// Places the picture [node] between its insets as Chrome does: at the
  /// size its content, ratio and own width and height give, never stretched
  /// to the insets, with auto margins taking the room left on an axis whose
  /// insets are both set.
  (double, double) _positionPicture(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    PlacementFrame frame, {
    required double? left,
    required double? right,
    required double? top,
    required double? bottom,
    int container = DocumentArena.noNode,
  }) {
    final roomWidth = switch ((left, right)) {
      (final from?, final to?) => math.max(0.0, frame.width - from - to),
      _ => frame.width,
    };
    engine.block.layout(
      node,
      roomWidth,
      containingHeight: frame.height,
      bfcRoot: true,
    );
    final boxWidth = engine.width(node);
    final boxHeight = engine.height(node);
    final spareX = roomWidth - boxWidth - _fixedX(metrics);
    final marginLeft = switch ((left, right)) {
      (_?, _?) when metrics.autoMarginLeft => switch (metrics.autoMarginRight) {
        true => spareX / 2,
        false => spareX,
      },
      _ when metrics.autoMarginLeft => 0.0,
      _ => metrics.marginLeft,
    };
    final marginTop = _verticalMargin(
      metrics,
      top: top,
      bottom: bottom,
      room: frame.height - boxHeight,
    );
    final placedX = switch ((left, right)) {
      (final from?, _) => frame.x + from + marginLeft,
      (null, final to?) =>
        frame.x + frame.width - to - metrics.marginRight - boxWidth,
      _ => frame.x + marginLeft,
    };
    final placedY = switch ((top, bottom)) {
      (final from?, _) => frame.y + from + marginTop,
      (null, final to?) =>
        frame.y + frame.height - to - metrics.marginBottom - boxHeight,
      _ => frame.y + marginTop,
    };
    final parent = engine.arena.flatParent(node);
    final (parentX, parentY) = _origin(parent);
    final store = engine.store;
    // Set on both axes, as in [_position].
    final (skippedX, skippedY) = switch (style.position == Kw.fixed) {
      true => _skippedOffsets(parent, container),
      false => (0.0, 0.0),
    };
    engine.setPosition(
      node,
      placedX - skippedX - parentX,
      placedY - skippedY - parentY,
    );
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    return (placedX, placedY);
  }

  /// The left margin of the positioned box [node] whose containing block
  /// is [room] wider than it, as CSS solves it: auto margins share what
  /// both insets leave, and are 0 when either inset is auto. Laid out as a
  /// block in flow, the box had them centre it in its whole containing
  /// block, and a `-webkit-center` there moved it. Where the insets leave
  /// less than nothing, the end margin gives way.
  double _horizontalMargin(
    int node,
    ComputedStyle style,
    BoxMetrics metrics, {
    required double? left,
    required double? right,
    required double room,
  }) {
    var marginLeft = switch (metrics.autoMarginLeft) {
      true => 0.0,
      false => metrics.marginLeft,
    };
    var marginRight = switch (metrics.autoMarginRight) {
      true => 0.0,
      false => metrics.marginRight,
    };
    if ((left, right) case (final from?, final to?)) {
      final spare = room - from - to - marginLeft - marginRight;
      final fromRight = style.keywordOf(Prop.direction) == Kw.rtl;
      switch ((metrics.autoMarginLeft, metrics.autoMarginRight)) {
        case (true, true) when spare >= 0:
          marginLeft = spare / 2;
          marginRight = spare / 2;
        case (true, true) when fromRight:
          marginLeft = spare;
        case (true, true):
          marginRight = spare;
        case (true, false):
          marginLeft = spare;
        case (false, true):
          marginRight = spare;
        case (false, false):
          break;
      }
    }
    final store = engine.store;
    store.marginLeft[node] = marginLeft;
    store.marginRight[node] = marginRight;
    return marginLeft;
  }

  /// The horizontal margins of [metrics] that are not auto.
  static double _fixedX(BoxMetrics metrics) {
    var fixed = 0.0;
    if (!metrics.autoMarginLeft) fixed += metrics.marginLeft;
    if (!metrics.autoMarginRight) fixed += metrics.marginRight;
    return fixed;
  }

  /// Where the margin box of an absolutely positioned child of the flex
  /// container [parent] stands without insets, from the parent's border box:
  /// aligned in the content box as the container's only item would be, by
  /// `justify-content` and `align-self`, its outer size [outerWidth] by
  /// [outerHeight]; `null` when [parent] is not a flex container. Where the
  /// container reads [fromRight], its horizontal axis starts at the right:
  /// the main axis of a row, the cross axis of a column.
  (double, double)? _flexStatic(
    int parent,
    ComputedStyle parentStyle,
    ComputedStyle style,
    double outerWidth,
    double outerHeight, {
    required bool fromRight,
  }) {
    final display = parentStyle.display;
    if (display != Kw.flex && display != Kw.inlineFlex) return null;
    final direction = parentStyle.keywordOf(Prop.flexDirection);
    final isRow = direction != Kw.column && direction != Kw.columnReverse;
    final reversed =
        direction == Kw.rowReverse || direction == Kw.columnReverse;
    final justify = parentStyle.keywordOf(Prop.justifyContent);
    final mainShare = switch (justify) {
      Kw.center || Kw.spaceAround || Kw.spaceEvenly => 0.5,
      Kw.end => 1.0,
      Kw.start => 0.0,
      Kw.flexEnd => switch (reversed) {
        true => 0.0,
        false => 1.0,
      },
      _ => switch (reversed) {
        true => 1.0,
        false => 0.0,
      },
    };
    final ownAlign = style.keywordOf(Prop.alignSelf);
    final align = switch (ownAlign) {
      Kw.auto || Kw.normal => parentStyle.keywordOf(Prop.alignItems),
      _ => ownAlign,
    };
    final alongCross = switch (align) {
      Kw.center => 0.5,
      Kw.flexEnd || Kw.end || Kw.selfEnd => 1.0,
      _ => 0.0,
    };
    // A container that wraps in reverse starts its cross axis at the end.
    final crossShare = switch (parentStyle.keywordOf(Prop.flexWrap) ==
        Kw.wrapReverse) {
      true => 1 - alongCross,
      false => alongCross,
    };
    final width = engine.width(parent);
    final box = BoxMetrics(parentStyle, width, engine.units);
    final contentWidth = width - box.extraWidth;
    final contentHeight = engine.height(parent) - box.extraHeight;
    final left = box.borderLeft + box.paddingLeft;
    final top = box.borderTop + box.paddingTop;
    final (startX, shareY) = switch (isRow) {
      true => (mainShare, crossShare),
      false => (crossShare, mainShare),
    };
    final shareX = switch (fromRight) {
      true => 1 - startX,
      false => startX,
    };
    return (
      left + (contentWidth - outerWidth) * shareX,
      top + (contentHeight - outerHeight) * shareY,
    );
  }

  /// Where the out-of-flow box of [style] whose insets leave it where the
  /// grid container [parent] would put it stands, from the parent's border
  /// box, its outer size [outerWidth] by [outerHeight]: in its grid area
  /// [area] when the grid holds it, else in the grid's content box,
  /// aligned by justify-self and align-self (or the grid's items), normal
  /// and stretch as start; `null` when [parent] is no grid container.
  (double, double)? _gridStatic(
    int parent,
    ComputedStyle parentStyle,
    ComputedStyle style,
    double outerWidth,
    double outerHeight,
    PlacementFrame? area,
  ) {
    final display = parentStyle.display;
    if (display != Kw.grid && display != Kw.inlineGrid) return null;
    final rightToLeft = parentStyle.keywordOf(Prop.direction) == Kw.rtl;
    final rect = switch (area) {
      final held? => held,
      null => () {
        final width = engine.width(parent);
        final box = BoxMetrics(parentStyle, width, engine.units);
        return (
          x: box.borderLeft + box.paddingLeft,
          y: box.borderTop + box.paddingTop,
          width: width - box.extraWidth,
          height: engine.height(parent) - box.extraHeight,
        );
      }(),
    };
    final justify = switch (style.keywordOf(Prop.justifySelf)) {
      Kw.auto => parentStyle.keywordOf(Prop.justifyItems),
      final own => own,
    };
    final align = switch (style.keywordOf(Prop.alignSelf)) {
      Kw.auto => parentStyle.keywordOf(Prop.alignItems),
      final own => own,
    };
    // How far along its axis the box goes, read from the start.
    final across = switch (justify) {
      Kw.center => 0.5,
      Kw.end || Kw.flexEnd || Kw.selfEnd => 1.0,
      _ => 0.0,
    };
    final shareX = switch ((justify, rightToLeft)) {
      (Kw.left, _) => 0.0,
      (Kw.right, _) => 1.0,
      (_, true) => 1 - across,
      _ => across,
    };
    final shareY = switch (align) {
      Kw.center => 0.5,
      Kw.end || Kw.flexEnd || Kw.selfEnd => 1.0,
      _ => 0.0,
    };
    return (
      rect.x + (rect.width - outerWidth) * shareX,
      rect.y + (rect.height - outerHeight) * shareY,
    );
  }

  /// Where a box [size] long starts in the room from [start] to [end] of
  /// [origin]'s frame, its margins around it, by [align]. A box centred on
  /// its anchor is kept inside the room while it fits there.
  static double _aligned(
    double origin,
    double start,
    double end,
    double marginStart,
    double marginEnd,
    double size,
    AreaAlignment align,
  ) {
    switch (align) {
      case AlignFraction(:final fraction):
        return origin +
            start +
            marginStart +
            (end - start - marginStart - marginEnd - size) * fraction;
      case AlignCentreOn(:final position):
        final outer = size + marginStart + marginEnd;
        final low = origin + start;
        final high = math.max(low, origin + end - outer);
        final centred = origin + position - outer / 2;
        return centred.clamp(low, high) + marginStart;
    }
  }

  /// Records what holds [node] now that it is placed: its ancestors'
  /// overflow, or for a fixed box on the viewport the flags that keep it
  /// painted.
  void _finish(int node, ComputedStyle style, BoxMetrics metrics) {
    if (metrics.extraWidth < 0) return;
    switch (style.position == Kw.fixed && engine.isViewportFixed(node)) {
      case true:
        _markEscapes(node);
      case false:
        _extendAncestors(node);
    }
  }

  /// The top margin of an out-of-flow box: automatic margins share the room
  /// left between the two insets, even a negative one, so a box taller
  /// than that room stands centred in it as in Chrome; they are zero when
  /// only one inset is set.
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
    final spare = room - top - bottom - fixedBottom;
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
