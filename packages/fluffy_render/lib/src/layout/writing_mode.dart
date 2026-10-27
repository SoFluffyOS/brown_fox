import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// Boxes whose lines run vertically inside a parent whose lines run across:
/// orthogonal flows. Such a box, the root of the flow, takes its place in
/// its parent as any box does; inside it, everything is laid out as if the
/// box were turned a quarter turn, its height as the width lines fill, and
/// drawn turned back. Lines of `vertical-rl` and `sideways-rl` stack from
/// the right with their glyphs turned clockwise; `sideways-lr` lines stack
/// from the left with their glyphs turned the other way.
///
/// `vertical-lr` lines and blocks stack from the left with their glyphs
/// turned clockwise, which no turn gives: the flow is drawn mirrored across
/// its diagonal, so blocks and lines stack from the left, and each line is
/// drawn flipped within its own band, so what it holds stands as in
/// `vertical-rl` (see [flipsLines]). What is on a line, inline boxes and
/// inline blocks with all they hold, reads its sides as in `vertical-rl`.
///
/// Inside the flow, styles are read turned: a box's `height` is the width
/// layout gives it, its `padding-top` the padding at the start of its lines,
/// and so on, so layout, painting and hit testing work in the turned frame
/// unchanged.
final class WritingModes {
  WritingModes(this._arena, this._styles);

  final DocumentArena _arena;
  final StyleEngine _styles;

  /// Whether any box on the page writes vertically.
  bool get inUse => _styles.usesVerticalWriting;

  /// Lane `prop` of a turned style is lane `from[prop]` of the style as
  /// written: clockwise for lines stacking from the right.
  static final List<int> clockwise = _table(
    left: Prop.top,
    right: Prop.bottom,
    top: Prop.right,
    bottom: Prop.left,
  );

  /// Counterclockwise, for `sideways-lr`.
  static final List<int> counterclockwise = _table(
    left: Prop.bottom,
    right: Prop.top,
    top: Prop.left,
    bottom: Prop.right,
  );

  /// Mirrored across the diagonal, for the blocks of `vertical-lr`.
  static final List<int> transposed = _table(
    left: Prop.top,
    right: Prop.bottom,
    top: Prop.left,
    bottom: Prop.right,
  );

  static List<int> _table({
    required int left,
    required int right,
    required int top,
    required int bottom,
  }) {
    final from = [for (var prop = 0; prop < Prop.count; prop++) prop];
    // Each side of the turned box and the physical side it shows on.
    final sides = {
      Prop.left: left,
      Prop.right: right,
      Prop.top: top,
      Prop.bottom: bottom,
    };
    int offset(int side) => side;
    int margin(int side) => _side(side, Prop.marginTop);
    int padding(int side) => _side(side, Prop.paddingTop);
    int borderWidth(int side) => _side(side, Prop.borderTopWidth);
    int borderStyle(int side) => _side(side, Prop.borderTopStyle);
    int borderColor(int side) => _side(side, Prop.borderTopColor);
    for (final MapEntry(key: turned, value: shown) in sides.entries) {
      from[offset(turned)] = offset(shown);
      from[margin(turned)] = margin(shown);
      from[padding(turned)] = padding(shown);
      from[borderWidth(turned)] = borderWidth(shown);
      from[borderStyle(turned)] = borderStyle(shown);
      from[borderColor(turned)] = borderColor(shown);
    }
    // A corner of the turned box shows where its two sides do.
    int corner(int vertical, int horizontal) =>
        switch ((vertical, horizontal)) {
          (Prop.top, Prop.left) => Prop.borderTopLeftRadius,
          (Prop.top, Prop.right) => Prop.borderTopRightRadius,
          (Prop.bottom, Prop.right) => Prop.borderBottomRightRadius,
          _ => Prop.borderBottomLeftRadius,
        };
    int shownCorner(int a, int b) {
      final vertical = switch (a == Prop.top || a == Prop.bottom) {
        true => a,
        false => b,
      };
      final horizontal = switch (a == Prop.top || a == Prop.bottom) {
        true => b,
        false => a,
      };
      return corner(vertical, horizontal);
    }

    for (final vertical in [Prop.top, Prop.bottom]) {
      for (final horizontal in [Prop.left, Prop.right]) {
        from[corner(vertical, horizontal)] = shownCorner(
          sides[vertical] ?? vertical,
          sides[horizontal] ?? horizontal,
        );
      }
    }
    void swap(int a, int b) {
      from[a] = b;
      from[b] = a;
    }

    swap(Prop.width, Prop.height);
    swap(Prop.minWidth, Prop.minHeight);
    swap(Prop.maxWidth, Prop.maxHeight);
    swap(Prop.overflowX, Prop.overflowY);
    return from;
  }

  /// The property of [side] (one of `Prop.top`, `right`, `bottom`, `left`)
  /// in the group of four starting at [topProp] in top, right, bottom, left
  /// order.
  static int _side(int side, int topProp) => switch (side) {
    Prop.top => topProp,
    Prop.right => topProp + 1,
    Prop.bottom => topProp + 2,
    _ => topProp + 3,
  };

  /// Whether lines stack from the left in the turned frame, glyphs turned
  /// counterclockwise.
  static bool turnsBack(int mode) => mode == Kw.sidewaysLr;

  /// Whether the flow is drawn mirrored across its diagonal rather than
  /// turned.
  static bool mirrors(int mode) => mode == Kw.verticalLr;

  /// The style [node] is laid out and drawn with: [base] as written, or
  /// turned when the node sits inside an orthogonal flow, below its root.
  ComputedStyle styleOf(int node, ComputedStyle base) {
    if (!base.writesVertically) return base;
    final parent = _arena.flatParent(node);
    if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
      return base;
    }
    final mode = base.writingMode;
    if (_styles.styleOf(parent).writingMode != mode) return base;
    final (:root, :onLine) = _flowOf(node, mode);
    if (root == DocumentArena.noNode) return base;
    return turned(node, mode, onLine: onLine);
  }

  /// The style of [node] turned for writing [mode], as a box on a line
  /// reads it with [onLine].
  ComputedStyle turned(int node, int mode, {bool onLine = false}) {
    final pool = _styles.pool;
    final table = switch (mode) {
      Kw.sidewaysLr => counterclockwise,
      Kw.verticalLr when !onLine => transposed,
      _ => clockwise,
    };
    return pool[pool.permuted(_arena.styleId[node], table)];
  }

  /// Whether the lines of the block [node] are each drawn flipped within
  /// their band: a block of a `vertical-lr` flow not itself on a line.
  bool flipsLines(int node) {
    if (!inUse || !_arena.isElement(node)) return false;
    final style = _styles.styleOf(node);
    if (!mirrors(style.writingMode)) return false;
    if (isRoot(node)) return true;
    final (:root, :onLine) = _flowOf(node, style.writingMode);
    return root != DocumentArena.noNode && !onLine;
  }

  /// Whether [node] is laid out turned: the root of an orthogonal flow or
  /// a box inside one.
  bool laysOutTurned(int node) {
    if (!inUse || !_arena.isElement(node)) return false;
    if (isRoot(node)) return true;
    final mode = _styles.styleOf(node).writingMode;
    if (mode == Kw.horizontalTb) return false;
    return _flowOf(node, mode).root != DocumentArena.noNode;
  }

  /// Whether [node] stands on a line of its parent: an inline box or an
  /// inline block, other than an item of a flex or grid container.
  bool isOnLine(int node) {
    final parent = _arena.flatParent(node);
    if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
      return false;
    }
    final blockified = switch (_styles.styleOf(parent).display) {
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      _ => false,
    };
    if (blockified) return false;
    return switch (_styles.styleOf(node).display) {
      Kw.inline || Kw.inlineBlock || Kw.inlineFlex || Kw.inlineGrid => true,
      _ => false,
    };
  }

  /// The root of the orthogonal flow of writing [mode] that [node] is in,
  /// itself included, or none; and whether [node] or a box between it and
  /// the root stands on a line.
  ({int root, bool onLine}) _flowOf(int node, int mode) {
    var cursor = node;
    var onLine = false;
    while (true) {
      final parent = _arena.flatParent(cursor);
      if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
        return (root: DocumentArena.noNode, onLine: onLine);
      }
      if (_styles.styleOf(parent).writingMode != mode) {
        return (
          root: switch (isRoot(cursor)) {
            true => cursor,
            false => DocumentArena.noNode,
          },
          onLine: onLine,
        );
      }
      if (!onLine && isOnLine(cursor)) onLine = true;
      cursor = parent;
    }
  }

  /// Whether [node] starts an orthogonal flow: a block container writing
  /// vertically inside a parent that does not, other than the root element
  /// and the body, whose writing mode turns the page, which is not done.
  bool isRoot(int node) {
    if (!inUse || !_arena.isElement(node)) return false;
    final style = _styles.styleOf(node);
    if (!style.writesVertically) return false;
    final tag = _arena.tagAtom[node];
    if (tag == Atoms.html || tag == Atoms.body) return false;
    final parent = _arena.flatParent(node);
    if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
      return false;
    }
    final parentStyle = _styles.styleOf(parent);
    if (parentStyle.writingMode == style.writingMode) return false;
    // A flex or grid item is a block whatever its display says.
    final blockified = switch (parentStyle.display) {
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      _ => false,
    };
    return switch (style.display) {
      Kw.block || Kw.inlineBlock || Kw.listItem => true,
      Kw.inline => blockified,
      _ => false,
    };
  }

  /// [rect] in the turned frame of the root [node], whose border box is
  /// [width] by [height] as it stands, in the box's own frame.
  ui.Rect toPhysical(int node, ui.Rect rect, double width, double height) {
    final mode = _styles.styleOf(node).writingMode;
    if (mirrors(mode)) {
      return ui.Rect.fromLTWH(rect.top, rect.left, rect.height, rect.width);
    }
    return switch (turnsBack(mode)) {
      true => ui.Rect.fromLTWH(
        rect.top,
        height - rect.right,
        rect.height,
        rect.width,
      ),
      false => ui.Rect.fromLTWH(
        width - rect.bottom,
        rect.left,
        rect.height,
        rect.width,
      ),
    };
  }

  /// [point] in the box's own frame, taken into the turned frame of the
  /// root [node] of [width] by [height].
  ui.Offset toTurned(int node, ui.Offset point, double width, double height) {
    final mode = _styles.styleOf(node).writingMode;
    if (mirrors(mode)) return ui.Offset(point.dy, point.dx);
    return switch (turnsBack(mode)) {
      true => ui.Offset(height - point.dy, point.dx),
      false => ui.Offset(point.dy, width - point.dx),
    };
  }

  static final Float64List _diagonal = Float64List.fromList([
    0, 1, 0, 0, //
    1, 0, 0, 0, //
    0, 0, 1, 0, //
    0, 0, 0, 1, //
  ]);

  /// Turns [canvas], whose origin is the root [node]'s border box top left
  /// and which is [width] by [height], so the turned frame draws in place.
  void turnCanvas(ui.Canvas canvas, int node, double width, double height) {
    final mode = _styles.styleOf(node).writingMode;
    if (mirrors(mode)) {
      canvas.transform(_diagonal);
      return;
    }
    switch (turnsBack(mode)) {
      case true:
        canvas
          ..translate(0, height)
          ..rotate(-math.pi / 2);
      case false:
        canvas
          ..translate(width, 0)
          ..rotate(math.pi / 2);
    }
  }
}
