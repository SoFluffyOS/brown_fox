import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';
import 'package:fluffy_render/src/paint/box_decoration.dart';
import 'package:fluffy_render/src/paint/clip_shape.dart';

final class _Candidate {
  const _Candidate.box(
    this.node,
    this.x,
    this.y,
    this.width,
    this.height,
    this.shift,
    this.pointerX,
    this.pointerY,
  ) : run = null,
      parent = DocumentArena.noNode;

  const _Candidate.run(
    this.run,
    this.parent,
    this.x,
    this.y,
    this.shift,
    this.pointerX,
    this.pointerY,
  ) : node = DocumentArena.noNode,
      width = 0,
      height = 0;

  /// The pointer in this candidate's own space: transformed boxes see it
  /// through the inverse of their transform.
  final double pointerX;
  final double pointerY;

  /// How far the candidate's coordinates sit above document space: the
  /// scroll offset inside a fixed subtree, zero elsewhere.
  final double shift;

  final int node;
  final InlineRun? run;
  final int parent;
  final double x;
  final double y;
  final double width;
  final double height;
}

final class _Deferred {
  _Deferred(
    this.node,
    this.x,
    this.y,
    this.z,
    this.order, [
    this.scrollX = 0,
    this.scrollY = 0,
    this.mirror,
  ]);

  final int node;
  final double x;
  final double y;

  /// How far the boxes it was sent up out of had scrolled, which the
  /// pointer is moved by to meet it where it was laid out.
  final double scrollX;
  final double scrollY;
  final int z;
  final int order;
  var rank = 0;

  /// How near the viewer it stands in its layer's shared 3D space, 0
  /// outside one.
  var depth = 0.0;

  /// How the boxes it stands in mirror it, when they mirror what they hold.
  final Reflection? mirror;
}

/// The boxes left for one stacking context's positioned layer, or a
/// clipping box's, as the painter keeps them.
final class _Layer {
  _Layer(this.owner, [this.up]);

  /// The box whose layer this is.
  final int owner;

  final List<_Deferred> items = [];

  /// Where boxes with a negative `z-index` go instead, for a clipping box
  /// that is not a stacking context.
  final _Layer? up;

  /// How far the clipping box this layer is for has scrolled its content.
  var scrollX = 0.0;
  var scrollY = 0.0;
}

/// Finds the element under a point by walking the document in paint order and
/// answering with the last painted thing that contains it. Subtrees whose
/// extent excludes the point are never entered.
final class HitTester {
  HitTester(this.engine);

  final LayoutEngine engine;

  late final ThreeDSpace _space = ThreeDSpace(engine);

  /// Per box that shares its 3D space with its children, while they are
  /// visited: its matrix from the plane the space is flattened into, and
  /// the pointer on that plane.
  final Map<int, ({TransformMatrix matrix, double x, double y})> _spaces = {};
  static final TransformMatrix _identity = TransformMatrix.identity();

  final ClipShapes _clipShapes = ClipShapes();
  final BoxDecorationPainter _corners = BoxDecorationPainter();

  /// Whether the last [hitTest] landed on text rather than on a box, which
  /// shows the text cursor where CSS leaves the cursor `auto`.
  var hitText = false;

  /// The element at [viewportX], [viewportY] for a document scrolled by
  /// [scrollY], or [DocumentArena.noNode].
  int hitTest(double viewportX, double viewportY, {double scrollY = 0}) {
    hitText = false;
    _spaces.clear();
    final root = engine.rootElement();
    if (root == DocumentArena.noNode) return DocumentArena.noNode;
    final documentY = viewportY + scrollY;
    final candidates = <_Candidate>[];
    final context = _Layer(root);
    _absoluteTarget = context;
    _fixedTarget = context;
    _visitPage(root, viewportX, documentY, scrollY, candidates, context);
    var skippedInert = false;
    for (var index = candidates.length - 1; index >= 0; index--) {
      final candidate = candidates[index];
      final hit = _test(candidate, candidate.pointerX, candidate.pointerY);
      if (hit == DocumentArena.noNode) continue;
      final owner = _owner(hit);
      // What is inert is not there for a pointer, which goes on to what is
      // under it.
      if (engine.arena.isInert(owner)) {
        skippedInert = true;
        continue;
      }
      hitText = candidate.run != null && _onText;
      return owner;
    }
    // Where all there is to hit is out of reach, the page itself is hit.
    if (skippedInert) return root;
    return DocumentArena.noNode;
  }

  /// Visits the page, then the top layer over it.
  void _visitPage(
    int root,
    double viewportX,
    double documentY,
    double scrollY,
    List<_Candidate> candidates,
    _Layer context,
  ) {
    final top = switch (engine.arena.topLayer.isEmpty) {
      true => null,
      false => _Layer(root),
    };
    _topTarget = top;
    _visit(root, 0, 0, viewportX, documentY, scrollY, 0, candidates, context);
    _flush(candidates, context, viewportX, documentY, scrollY, under: 0);
    if (top == null) return;
    _flush(candidates, top, viewportX, documentY, scrollY);
    _topTarget = null;
  }

  /// Where the elements of the top layer go, whatever surrounds them.
  _Layer? _topTarget;

  /// Whether the last run tested was hit on a text node's glyphs.
  var _onText = false;

  /// The run of text under ([viewportX], [viewportY]) and the point in its
  /// paragraph's coordinates, for placing a text selection. A point beside
  /// the text of a line still finds its run, as a press past the end of a
  /// line selects up to it; a positioned box over the text hides it.
  ({InlineRun run, double x, double y})? textAt(
    double viewportX,
    double viewportY, {
    double scrollY = 0,
  }) {
    _spaces.clear();
    final root = engine.rootElement();
    if (root == DocumentArena.noNode) return null;
    final documentY = viewportY + scrollY;
    final candidates = <_Candidate>[];
    final context = _Layer(root);
    _absoluteTarget = context;
    _fixedTarget = context;
    _visitPage(root, viewportX, documentY, scrollY, candidates, context);
    for (var index = candidates.length - 1; index >= 0; index--) {
      final candidate = candidates[index];
      final px = candidate.pointerX;
      final py = candidate.pointerY;
      final run = candidate.run;
      if (run != null) {
        final left = candidate.x + run.x;
        final top = candidate.y + run.y;
        final inside =
            px >= left &&
            py >= top + run.extentTop &&
            px <= left + _runWidth(run) &&
            py <= top + run.height;
        if (inside) return (run: run, x: px - left, y: py - top);
        continue;
      }
      if (_test(candidate, px, py) == DocumentArena.noNode) continue;
      final covers = engine.style(candidate.node).position != Kw.staticPosition;
      if (covers) return null;
    }
    return null;
  }

  /// How far right of its left edge [run] reaches: its layout width, or,
  /// for lines a multi-column container moved across, as far as the
  /// furthest of them.
  static double _runWidth(InlineRun run) {
    final plan = run.columnPlan;
    if (plan == null) return run.layoutWidth;
    var across = 0.0;
    for (var index = 0; index < plan.length; index += 2) {
      across = math.max(across, plan[index]);
    }
    return run.layoutWidth + across;
  }

  /// A generated `::before` or `::after` box answers for its element.
  int _owner(int node) {
    final arena = engine.arena;
    var result = node;
    while (result != DocumentArena.noNode && arena.isPseudo(result)) {
      result = arena.flatParent(result);
    }
    return result;
  }

  void _visit(
    int node,
    double parentX,
    double parentY,
    double px,
    double py,
    double scrollY,
    double shift,
    List<_Candidate> candidates,
    _Layer context,
  ) {
    final style = engine.style(node);
    if (style.isDisplayNone) return;
    if (engine.deferral.isDeferred(node)) return;
    if (engine.anchorHidden(node)) return;
    final store = engine.store;
    var x = parentX + engine.x(node) + store.offsetX[node];
    final width = engine.width(node);
    final height = engine.height(node);
    var y = parentY + engine.y(node) + store.offsetY[node];
    if (style.position == Kw.sticky) {
      final parent = engine.arena.flatParent(node);
      final port = engine.stickyPort(node);
      x += engine.stickyShiftX(
        node,
        left: x,
        width: width,
        parentLeft: parentX,
        parentRight:
            parentX +
            switch (parent == DocumentArena.noNode) {
              true => double.infinity,
              false => engine.width(parent),
            },
        scrollX: switch (port) {
          final view? => view.left + view.scrollX,
          null => 0,
        },
        viewWidth: port?.width,
      );
      final parentHeight = switch (parent == DocumentArena.noNode) {
        true => double.infinity,
        false => engine.height(parent),
      };
      y += engine.stickyShift(
        node,
        top: y,
        height: height,
        parentTop: parentY,
        parentBottom: parentY + parentHeight,
        scrollY: switch (port) {
          final view? => view.top + view.scroll,
          null => scrollY + shift,
        },
        viewHeight: port?.height,
      );
    }
    final right = math.max(width, store.overflowRight[node]);
    final bottom = math.max(height, store.overflowBottom[node]);
    // A transformed box tests the pointer in its own untransformed space.
    final animated = engine.animated.of(node);
    final threeD = _space.inUse && _space.touches(node, style);
    final inverse = switch (threeD) {
      true => null,
      false => _inverseTransform(
        node,
        style,
        animated?.transform,
        x,
        y,
        width,
        height,
      ),
    };
    if (inverse != null) {
      // A box turned edge on is met nowhere.
      (px, py) =
          inverse.projectPoint(px, py) ?? (double.infinity, double.infinity);
    }
    if (threeD) {
      final placed = _space.boxMatrix(
        node,
        style,
        left: x,
        top: y,
        width: width,
        height: height,
        parentLeft: parentX,
        parentTop: parentY,
        animated: animated?.transform,
      );
      // Inside a shared 3D space the pointer is met on the box's plane from
      // where it stands on the plane the space is flattened into.
      final outer = switch (_space.sharesParentSpace(node)) {
        true => _spaces[engine.arena.flatParent(node)],
        false => null,
      };
      final accumulated = switch ((outer, placed)) {
        (final shared?, final own?) => shared.matrix.multiply(own),
        (final shared?, null) => shared.matrix,
        (null, final own?) => own,
        (null, null) => _identity,
      };
      final (rootX, rootY) = switch (outer) {
        final shared? => (shared.x, shared.y),
        null => (px, py),
      };
      if (style.hidesBackface && accumulated.showsBack) return;
      if (style.keeps3D) {
        _spaces[node] = (matrix: accumulated, x: rootX, y: rootY);
      }
      if (outer != null || placed != null) {
        (px, py) =
            accumulated.inverse()?.projectPoint(rootX, rootY) ??
            (double.infinity, double.infinity);
      }
    }
    // What a clip-path or a clip cuts away is not there for the pointer, nor
    // is anything the box holds, all of which it clips.
    if (_cutAway(style, x, y, width, height, px, py)) return;
    final outside = px < x || py < y || px > x + right || py > y + bottom;
    if (outside && store.escapes[node] & LayoutStore.escapesCull == 0) return;

    final order = engine.paintOrder;
    final stacking = animated != null || order.isStackingContext(node, style);
    final clips = style.clipsContent;
    final positioned = style.position != Kw.staticPosition;
    final turns = engine.writing.inUse && engine.writing.isRoot(node);
    final flushesHere = stacking || clips || turns;
    final local = switch (flushesHere) {
      true => _Layer(
        node,
        switch (stacking) {
          true => null,
          false => context,
        },
      ),
      false => context,
    };
    if (!outside) {
      candidates.add(_Candidate.box(node, x, y, width, height, shift, px, py));
      if (engine.arena.tagAtom[node] == _svgAtom) {
        _visitForeignObjects(node, px, py, scrollY, shift, candidates, context);
      }
    }
    // Boxes with a negative `z-index` go under the content of a layer that
    // keeps them, above its own box.
    final under = candidates.length;
    final savedAbsolute = _absoluteTarget;
    final savedFixed = _fixedTarget;
    if (stacking) {
      _absoluteTarget = local;
      _fixedTarget = local;
    } else if (positioned) {
      _absoluteTarget = local;
    }
    // The boxes left for this one's layer see the pointer as its content
    // does: moved by its scroll, turned with an orthogonal flow.
    final (contentX, contentY) = _visitContent(
      node,
      style,
      x,
      y,
      width,
      height,
      px,
      py,
      scrollY,
      shift,
      candidates,
      local,
    );
    _absoluteTarget = savedAbsolute;
    _fixedTarget = savedFixed;
    if (flushesHere) {
      _flush(
        candidates,
        local,
        contentX,
        contentY,
        scrollY,
        under: switch (local.up) {
          null => under,
          _ => null,
        },
      );
    }
  }

  late final int _svgAtom = engine.arena.atoms.intern('svg');

  /// Tests the HTML content of the `<foreignObject>` elements of the `<svg>`
  /// [svg] over it, the pointer carried from the page into each one's user
  /// space and from there to where its content is laid out.
  void _visitForeignObjects(
    int svg,
    double px,
    double py,
    double scrollY,
    double shift,
    List<_Candidate> candidates,
    _Layer context,
  ) {
    final arena = engine.arena;
    final atom = arena.atoms.lookup('foreignobject');
    if (atom < 0) return;
    final objects = engine.foreignObjects;
    for (final node in arena.descendants(svg)) {
      if (arena.tagAtom[node] != atom) continue;
      if (objects.outerSvg(node) != svg) continue;
      final placed = objects.placeOf(node, svg);
      if (placed == null) continue;
      final (matrix, box) = placed;
      final inverse = matrix.inverse();
      if (inverse == null) continue;
      final (userX, userY) = inverse.apply(px, py);
      final corner = engine.borderBoxInDocument(node).topLeft;
      final store = engine.store;
      _visit(
        node,
        corner.dx - engine.x(node) - store.offsetX[node],
        corner.dy - engine.y(node) - store.offsetY[node],
        corner.dx + userX - box.left,
        corner.dy + userY - box.top,
        scrollY,
        shift,
        candidates,
        context,
      );
    }
  }

  /// Where an absolutely positioned box goes, as in the painter: the layer
  /// of its containing block, unless a stacking context comes between.
  _Layer? _absoluteTarget;

  /// Where a fixed box goes: the nearest stacking context's layer.
  _Layer? _fixedTarget;

  (double, double) _visitContent(
    int node,
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
    double px,
    double py,
    double scrollY,
    double shift,
    List<_Candidate> candidates,
    _Layer local,
  ) {
    final store = engine.store;
    final order = engine.paintOrder;
    final clips = style.clipsContent;
    // A clipping box clips what it holds at its padding box, rounded at
    // that box's corners: its border is its own.
    final insideBox = switch (clips) {
      true =>
        _withinPaddingBox(style, x, y, width, height, px, py) &&
            _withinCorners(style, x, y, width, height, px, py, padding: true),
      false => px >= x && py >= y && px <= x + width && py <= y + height,
    };
    if (clips && !insideBox) {
      // What the box clips cannot be hit outside it, but a box positioned
      // against one further out is not clipped by it.
      _deferOutOfFlow(node, x, y, local, escapingOnly: true);
      return (px, py);
    }

    // Inside a scrolled box the content sits that far from where it is laid
    // out, so the pointer is moved the other way for everything below it.
    var childPx = px;
    var childPy = py;
    if (clips && !_propagates(node)) {
      final scroll = engine.scrollOf(node);
      childPx += scroll.dx;
      childPy += scroll.dy;
      local
        ..scrollX = scroll.dx
        ..scrollY = scroll.dy;
    }
    // What an orthogonal flow holds is laid out turned, from the box's top
    // left: the pointer is turned with it.
    var originX = x;
    var originY = y;
    final writing = engine.writing;
    if (writing.inUse && writing.isRoot(node)) {
      final turned = writing.toTurned(
        node,
        ui.Offset(childPx - x, childPy - y),
        width,
        height,
      );
      childPx = turned.dx;
      childPy = turned.dy;
      originX = 0;
      originY = 0;
    }
    // The boxes left for this box's layer are painted outside what it
    // mirrors, and see the pointer as it is before that.
    final flushX = childPx;
    final flushY = childPy;
    if (writing.inUse) {
      final (:block, :lines) = engine.mirrorSums(node);
      if (lines case final sum?) childPx = 2 * originX + sum - childPx;
      if (block case final sum?) childPy = 2 * originY + sum - childPy;
    }
    final items = store.paintItems[node];
    final runs = store.runs[node];
    // The lines of a `vertical-lr` flow are drawn flipped within their
    // bands, and the pointer is flipped with the line it is on.
    final flips = writing.inUse && writing.flipsLines(node);
    if (items != null) {
      for (final item in items) {
        if (item < 0) {
          final run = runs?[-1 - item];
          if (run == null) continue;
          final runPy = switch (flips) {
            true => originY + engine.flippedLines.flipY(run, childPy - originY),
            false => childPy,
          };
          candidates.add(
            _Candidate.run(
              run,
              node,
              originX,
              originY,
              shift,
              childPx,
              runPy,
            ),
          );
          for (final atomic in run.atomics) {
            if (order.isLayer(atomic, engine.style(atomic))) {
              _defer(local, atomic, originX, originY);
              continue;
            }
            _visit(
              atomic,
              originX,
              originY,
              childPx,
              runPy,
              scrollY,
              shift,
              candidates,
              local,
            );
          }
          continue;
        }
        if (order.isLayer(item, engine.style(item))) {
          _defer(local, item, originX, originY);
          continue;
        }
        _visit(
          item,
          originX,
          originY,
          childPx,
          childPy,
          scrollY,
          shift,
          candidates,
          local,
        );
      }
    }
    _deferOutOfFlow(node, originX, originY, local, escapingOnly: false);
    return (flushX, flushY);
  }

  void _deferOutOfFlow(
    int node,
    double x,
    double y,
    _Layer local, {
    required bool escapingOnly,
  }) {
    final floating = engine.store.outOfFlow[node];
    if (floating == null) return;
    final topLayer = engine.arena.topLayer;
    for (final child in floating) {
      if (topLayer.isNotEmpty && topLayer.contains(child)) {
        _defer(_topTarget ?? local, child, x, y);
        continue;
      }
      final target = switch (engine.style(child).position == Kw.fixed) {
        true => _fixedTarget,
        false => _absoluteTarget,
      };
      final layer = target ?? local;
      if (escapingOnly && identical(layer, local)) continue;
      _defer(layer, child, x, y);
    }
  }

  TransformMatrix? _inverseTransform(
    int node,
    ComputedStyle style,
    TransformList? animated,
    double x,
    double y,
    double width,
    double height,
  ) => engine
      .boxTransform(
        node,
        style,
        left: x,
        top: y,
        width: width,
        height: height,
        animated: animated,
      )
      ?.inverse();

  bool _propagates(int node) {
    final tag = engine.arena.tagAtom[node];
    return tag == Atoms.html || tag == Atoms.body;
  }

  void _defer(_Layer context, int node, double x, double y) {
    final style = engine.style(node);
    if (style.isDisplayNone) return;
    final z = engine.paintOrder.zIndex(node, style);
    var target = context;
    var scrollX = 0.0;
    var scrollY = 0.0;
    while (z < 0) {
      final outer = target.up;
      if (outer == null) break;
      scrollX += target.scrollX;
      scrollY += target.scrollY;
      target = outer;
    }
    target.items.add(
      _Deferred(
        node,
        x,
        y,
        z,
        target.items.length,
        scrollX,
        scrollY,
        switch (engine.writing.inUse) {
          true => engine.placedMirrors.of(node, x, y, target.owner),
          false => null,
        },
      ),
    );
  }

  static int _paintsBefore(_Deferred a, _Deferred b) {
    final byZ = a.z.compareTo(b.z);
    if (byZ != 0) return byZ;
    final byDepth = a.depth.compareTo(b.depth);
    if (byDepth != 0) return byDepth;
    final byRank = a.rank.compareTo(b.rank);
    if (byRank != 0) return byRank;
    return a.order.compareTo(b.order);
  }

  /// Ranks the items from [start] on and sorts them into place among the
  /// sorted ones from [sorted] back, as the painter does.
  void _sortFrom(List<_Deferred> list, int sorted, int start) {
    if (list.length - sorted < 2) return;
    final order = engine.paintOrder;
    for (var index = start; index < list.length; index++) {
      list[index].rank = order.rank(list[index].node);
    }
    for (
      var index = math.max(start, sorted + 1);
      index < list.length;
      index++
    ) {
      final item = list[index];
      var slot = index;
      while (slot > sorted && _paintsBefore(list[slot - 1], item) > 0) {
        list[slot] = list[slot - 1];
        slot--;
      }
      list[slot] = item;
    }
  }

  void _flush(
    List<_Candidate> candidates,
    _Layer context,
    double px,
    double py,
    double scrollY, {
    int? under,
  }) {
    final list = context.items;
    if (list.isEmpty) return;
    // The boxes of a shared 3D space are met far to near, as painted.
    if (_spaces[context.owner] case final space?) {
      final arena = engine.arena;
      for (final item in list) {
        if (arena.flatParent(item.node) != context.owner) continue;
        item.depth = _space.depthIn(space.matrix, item.node, item.x, item.y);
      }
    }
    _sortFrom(list, 0, 0);
    // Those with a negative `z-index` are found while the rest is visited,
    // and go [under] it.
    final negatives = <_Deferred>[];
    for (var index = 0; index < list.length; index++) {
      final item = list[index];
      if (under != null && item.z < 0) {
        negatives.add(item);
        continue;
      }
      final count = list.length;
      _flushOne(candidates, item, px, py, scrollY, context);
      if (list.length != count) _sortFrom(list, index + 1, count);
    }
    list.clear();
    if (under == null || negatives.isEmpty) return;
    final below = <_Candidate>[];
    negatives.sort(_paintsBefore);
    for (final item in negatives) {
      _flushOne(below, item, px, py, scrollY, context);
    }
    candidates.insertAll(under, below);
  }

  void _flushOne(
    List<_Candidate> candidates,
    _Deferred item,
    double px,
    double py,
    double scrollY,
    _Layer context,
  ) {
    final node = item.node;
    final topLayer = engine.arena.topLayer;
    final atTop = topLayer.isNotEmpty && topLayer.contains(node);
    if (atTop) _addBackdrop(candidates, node, px, py, scrollY);
    final isFixed = engine.isViewportFixed(node);
    if (!isFixed && !atTop) {
      var pointerX = px + item.scrollX;
      var pointerY = py + item.scrollY;
      if (item.mirror case final mirror?) {
        pointerX = mirror.scaleX * (pointerX - mirror.shiftX);
        pointerY = mirror.scaleY * (pointerY - mirror.shiftY);
      }
      _visit(
        node,
        item.x,
        item.y,
        pointerX,
        pointerY,
        scrollY,
        0,
        candidates,
        context,
      );
      return;
    }
    // A fixed box is laid out against the viewport but stored relative to
    // its parent, so it is placed from the parent's own origin.
    final (parentX, parentY) = engine.layoutOrigin(
      engine.arena.flatParent(node),
    );
    _visit(
      node,
      parentX,
      parentY,
      switch (isFixed) {
        true => px - (engine.scrolledAcross - engine.acrossAtLayout),
        false => px,
      },
      switch (isFixed) {
        true => py - scrollY,
        false => py,
      },
      scrollY,
      switch (isFixed) {
        true => scrollY,
        false => 0,
      },
      candidates,
      context,
    );
  }

  /// The `::backdrop` of a top layer element covers the viewport, and a
  /// press on it lands on the element it belongs to.
  void _addBackdrop(
    List<_Candidate> candidates,
    int node,
    double px,
    double py,
    double scrollY,
  ) {
    final backdrop = engine.styles.backdropOf(node);
    if (backdrop == null) return;
    final style = backdrop.style;
    if (style.isDisplayNone) return;
    if (style.keywordOf(Prop.pointerEvents) == Kw.none) return;
    candidates.add(
      _Candidate.box(
        node,
        0,
        0,
        engine.viewportWidth,
        engine.viewportHeight,
        scrollY,
        px - (engine.scrolledAcross - engine.acrossAtLayout),
        py - scrollY,
      ),
    );
  }

  int _test(_Candidate candidate, double px, double py) {
    final run = candidate.run;
    if (run != null) {
      return _testRun(run, candidate.parent, candidate.x, candidate.y, px, py);
    }
    final node = candidate.node;
    final style = engine.style(node);
    if (!style.isVisible) return DocumentArena.noNode;
    if (style.keywordOf(Prop.pointerEvents) == Kw.none) {
      return DocumentArena.noNode;
    }
    final inside =
        px >= candidate.x &&
        py >= candidate.y &&
        px <= candidate.x + candidate.width &&
        py <= candidate.y + candidate.height;
    if (!inside) return DocumentArena.noNode;
    final rounded = _withinCorners(
      style,
      candidate.x,
      candidate.y,
      candidate.width,
      candidate.height,
      px,
      py,
    );
    if (!rounded) return DocumentArena.noNode;
    return node;
  }

  /// Whether ([px], [py]) is inside the padding box of the border box at
  /// ([x], [y]) of [style].
  bool _withinPaddingBox(
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
    double px,
    double py,
  ) {
    final metrics = BoxMetrics(style, width, engine.units);
    return px >= x + metrics.borderLeft &&
        py >= y + metrics.borderTop &&
        px <= x + width - metrics.borderRight &&
        py <= y + height - metrics.borderBottom;
  }

  /// Whether ([px], [py]), inside the border box at ([x], [y]) of [style],
  /// is inside its rounded corners too, or those of its [padding] box.
  bool _withinCorners(
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
    double px,
    double py, {
    bool padding = false,
  }) {
    final border = _corners.roundedBox(style, x, y, width, height);
    if (border.isRect) return true;
    final box = switch (padding) {
      true => _corners.paddingBox(style, border),
      false => border,
    };
    // The far edges, which a rounded rectangle leaves out, count as inside,
    // as they do for a square box.
    return box.contains(
      ui.Offset(
        math.min(px, box.right - _farEdge),
        math.min(py, box.bottom - _farEdge),
      ),
    );
  }

  static const double _farEdge = 1e-6;

  /// Whether the clip-path or `clip` of [style] cuts ([px], [py]) away
  /// from the border box at ([x], [y]).
  bool _cutAway(
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
    double px,
    double py,
  ) {
    final path = _clipShapes.pathOf(
      style,
      engine.arena.atoms,
      ui.Rect.fromLTWH(x, y, width, height),
      engine.units,
      rootFontSize: engine.rootFontSize,
    );
    if (path == null) return false;
    return !path.contains(ui.Offset(px, py));
  }

  int _testRun(
    InlineRun run,
    int block,
    double originX,
    double originY,
    double px,
    double py,
  ) {
    final left = originX + run.x;
    final top = originY + run.y;
    final outside =
        px < left ||
        py < top + run.extentTop ||
        px > left + _runWidth(run) ||
        py > top + run.height;
    if (outside) return DocumentArena.noNode;
    final paragraph = engine.inline.paragraphFor(run);
    final localX = px - left;
    final localY = py - top;
    bool within(int start, int end) {
      for (final rect in paragraph.getBoxesForRange(start, end)) {
        final inside =
            localX >= rect.left &&
            localX <= rect.right &&
            localY >= rect.top &&
            localY <= rect.bottom;
        if (inside) return true;
      }
      return false;
    }

    _onText = false;
    // A picture shown as its `alt` text in the line answers for itself.
    for (final span in run.spans) {
      if (!engine.arena.isElement(span.node)) continue;
      if (within(span.start, span.end)) return span.node;
    }
    for (final box in run.boxes) {
      if (!within(box.start, box.end)) continue;
      _onText = run.spans.any(
        (span) =>
            span.start < box.end &&
            span.end > box.start &&
            within(
              math.max(span.start, box.start),
              math.min(span.end, box.end),
            ),
      );
      return box.node;
    }
    for (final span in run.spans) {
      if (!within(span.start, span.end)) continue;
      _onText = true;
      final parent = engine.arena.flatParent(span.node);
      return switch (parent == DocumentArena.noNode) {
        true => block,
        false => parent,
      };
    }
    return DocumentArena.noNode;
  }
}
