import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';
import 'package:fluffy_render/src/svg/svg_transform.dart';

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
  const _Deferred(this.node, this.x, this.y, this.z, this.order);

  final int node;
  final double x;
  final double y;
  final int z;
  final int order;
}

/// Finds the element under a point by walking the document in paint order and
/// answering with the last painted thing that contains it. Subtrees whose
/// extent excludes the point are never entered.
final class HitTester {
  HitTester(this.engine);

  final LayoutEngine engine;

  /// Whether the last [hitTest] landed on text rather than on a box, which
  /// shows the text cursor where CSS leaves the cursor `auto`.
  var hitText = false;

  /// The element at [viewportX], [viewportY] for a document scrolled by
  /// [scrollY], or [DocumentArena.noNode].
  int hitTest(double viewportX, double viewportY, {double scrollY = 0}) {
    hitText = false;
    final root = engine.rootElement();
    if (root == DocumentArena.noNode) return DocumentArena.noNode;
    final documentY = viewportY + scrollY;
    final candidates = <_Candidate>[];
    final context = <_Deferred>[];
    _visit(root, 0, 0, viewportX, documentY, scrollY, 0, candidates, context);
    _flush(candidates, context, viewportX, documentY, scrollY);
    for (var index = candidates.length - 1; index >= 0; index--) {
      final candidate = candidates[index];
      final hit = _test(candidate, candidate.pointerX, candidate.pointerY);
      if (hit == DocumentArena.noNode) continue;
      hitText = candidate.run != null && _onText;
      return _owner(hit);
    }
    return DocumentArena.noNode;
  }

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
    final root = engine.rootElement();
    if (root == DocumentArena.noNode) return null;
    final documentY = viewportY + scrollY;
    final candidates = <_Candidate>[];
    final context = <_Deferred>[];
    _visit(root, 0, 0, viewportX, documentY, scrollY, 0, candidates, context);
    _flush(candidates, context, viewportX, documentY, scrollY);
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
            py >= top &&
            px <= left + run.layoutWidth &&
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
    List<_Deferred> context,
  ) {
    final style = engine.style(node);
    if (style.isDisplayNone) return;
    if (engine.deferral.isDeferred(node)) return;
    final store = engine.store;
    final x = parentX + engine.x(node) + store.offsetX[node];
    final width = engine.width(node);
    final height = engine.height(node);
    var y = parentY + engine.y(node) + store.offsetY[node];
    if (style.position == Kw.sticky) {
      final parent = engine.arena.flatParent(node);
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
        scrollY: scrollY + shift,
      );
    }
    final right = math.max(width, store.overflowRight[node]);
    final bottom = math.max(height, store.overflowBottom[node]);
    // A transformed box tests the pointer in its own untransformed space.
    final animated = engine.animated.of(node);
    final inverse = _inverseTransform(
      style,
      animated?.transform,
      x,
      y,
      width,
      height,
    );
    if (inverse != null) {
      final (localX, localY) = inverse.apply(px, py);
      px = localX;
      py = localY;
    }
    final outside = px < x || py < y || px > x + right || py > y + bottom;
    if (outside && store.escapes[node] & LayoutStore.escapesCull == 0) return;

    final stacking = animated != null || _isStacking(style);
    final clips = style.clipsContent;
    final flushesHere =
        stacking || (clips && style.position != Kw.staticPosition);
    final local = switch (flushesHere) {
      true => <_Deferred>[],
      false => context,
    };
    if (!outside) {
      candidates.add(_Candidate.box(node, x, y, width, height, shift, px, py));
    }
    final insideBox = px >= x && py >= y && px <= x + width && py <= y + height;
    if (clips && !insideBox) return;

    // Inside a scrolled box the content sits that far from where it is laid
    // out, so the pointer is moved the other way for everything below it.
    var childPx = px;
    var childPy = py;
    if (clips && !_propagates(node)) {
      final scroll = engine.scrollOf(node);
      childPx += scroll.dx;
      childPy += scroll.dy;
    }
    final items = store.paintItems[node];
    final runs = store.runs[node];
    if (items != null) {
      for (final item in items) {
        if (item < 0) {
          final run = runs?[-1 - item];
          if (run == null) continue;
          candidates.add(
            _Candidate.run(run, node, x, y, shift, childPx, childPy),
          );
          for (final atomic in run.atomics) {
            _visit(
              atomic,
              x,
              y,
              childPx,
              childPy,
              scrollY,
              shift,
              candidates,
              local,
            );
          }
          continue;
        }
        final childStyle = engine.style(item);
        final positioned = childStyle.position != Kw.staticPosition;
        if (positioned && childStyle.kindOf(Prop.zIndex) == ValueKind.number) {
          _defer(local, item, x, y);
          continue;
        }
        _visit(
          item,
          x,
          y,
          childPx,
          childPy,
          scrollY,
          shift,
          candidates,
          local,
        );
      }
    }
    final floating = store.outOfFlow[node];
    if (floating != null) {
      for (final child in floating) {
        _defer(local, child, x, y);
      }
    }
    if (flushesHere) _flush(candidates, local, px, py, scrollY);
  }

  Affine? _inverseTransform(
    ComputedStyle style,
    TransformList? animated,
    double x,
    double y,
    double width,
    double height,
  ) {
    final atoms = engine.arena.atoms;
    final matrix = style.transformMatrix(
      atoms,
      width: width,
      height: height,
      rootFontSize: engine.rootFontSize,
      animated: animated,
    );
    if (matrix == null || matrix.isIdentity) return null;
    var originX = width / 2;
    var originY = height / 2;
    final originAtom = style.rawAtom(Prop.transformOrigin);
    if (originAtom >= 0) {
      final words = atoms
          .resolve(originAtom)
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .toList();
      double axis(String word, double size) => switch (word) {
        'left' || 'top' => 0,
        'right' || 'bottom' => size,
        'center' => size / 2,
        _ => switch (ValueParser.length(word)) {
          final value? => value.percent * size / 100 + value.px,
          null => size / 2,
        },
      };
      if (words.isNotEmpty) originX = axis(words[0], width);
      if (words.length > 1) originY = axis(words[1], height);
    }
    final forward = Affine.translate(x + originX, y + originY)
        .multiply(matrix)
        .multiply(Affine.translate(-(x + originX), -(y + originY)));
    return forward.inverse();
  }

  bool _propagates(int node) {
    final tag = engine.arena.tagAtom[node];
    return tag == Atoms.html || tag == Atoms.body;
  }

  bool _isStacking(ComputedStyle style) {
    if (style.hasTransform) return true;
    if (style.opacity < 1) return true;
    if (style.position == Kw.staticPosition) return false;
    return style.kindOf(Prop.zIndex) == ValueKind.number;
  }

  void _defer(List<_Deferred> context, int node, double x, double y) {
    final style = engine.style(node);
    if (style.isDisplayNone) return;
    final z = switch (style.kindOf(Prop.zIndex)) {
      ValueKind.number => style.numberOf(Prop.zIndex).toInt(),
      _ => 0,
    };
    context.add(_Deferred(node, x, y, z, context.length));
  }

  void _flush(
    List<_Candidate> candidates,
    List<_Deferred> context,
    double px,
    double py,
    double scrollY,
  ) {
    if (context.isEmpty) return;
    context.sort((a, b) {
      final byZ = a.z.compareTo(b.z);
      if (byZ != 0) return byZ;
      return a.order.compareTo(b.order);
    });
    for (var index = 0; index < context.length; index++) {
      final item = context[index];
      final fixed = engine.style(item.node).position == Kw.fixed;
      if (fixed) {
        // A fixed box is laid out against the viewport but stored relative
        // to its parent, so it is placed from the parent's own origin.
        final (parentX, parentY) = _layoutOrigin(
          engine.arena.flatParent(item.node),
        );
        _visit(
          item.node,
          parentX,
          parentY,
          px,
          py - scrollY,
          scrollY,
          scrollY,
          candidates,
          context,
        );
        continue;
      }
      _visit(
        item.node,
        item.x,
        item.y,
        px,
        py,
        scrollY,
        0,
        candidates,
        context,
      );
    }
    context.clear();
  }

  /// Where [node] sits in the document from layout positions alone, ignoring
  /// the scroll of any container, as the painter places fixed boxes.
  (double, double) _layoutOrigin(int node) {
    var x = 0.0;
    var y = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      x += engine.x(cursor) + engine.store.offsetX[cursor];
      y += engine.y(cursor) + engine.store.offsetY[cursor];
      cursor = engine.arena.flatParent(cursor);
    }
    return (x, y);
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
    return node;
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
        py < top ||
        px > left + run.layoutWidth ||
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
