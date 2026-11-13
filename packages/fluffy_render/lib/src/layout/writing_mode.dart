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

  static bool _vertical(int mode) => mode != Kw.horizontalTb;

  /// The writing mode [node] is laid out in: its own, but for the root
  /// element, which writes as the body does when it has one, as the page
  /// takes its writing mode from the body.
  int modeOf(int node) {
    if (_arena.tagAtom[node] != Atoms.html) {
      return _styles.styleOf(node).writingMode;
    }
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (_arena.tagAtom[child] == Atoms.body) {
        return _styles.styleOf(child).writingMode;
      }
      child = _arena.flatNextSibling(child);
    }
    return _styles.styleOf(node).writingMode;
  }

  /// The style [node] is laid out and drawn with: [base] as written, or
  /// turned when its box stands in the turned frame of an orthogonal flow.
  ComputedStyle styleOf(int node, ComputedStyle base) {
    final parent = _arena.flatParent(node);
    if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
      return base;
    }
    // Frames turn where lines change from across to down, so a box and
    // its parent both writing across stand in the page's own frame.
    final across =
        !base.writesVertically &&
        !_vertical(_styles.styleOf(parent).writingMode);
    if (across && _arena.tagAtom[parent] != Atoms.html) return base;
    final root = _frameAbove(node).root;
    if (root == DocumentArena.noNode) return base;
    final frame = modeOf(root);
    if (!_vertical(frame)) return base;
    if (placedByViewport(node)) return base;
    return turnedBy(node, _tableOf(node));
  }

  /// Whether the offsets of [node] are read against the viewport of a page
  /// that writes across: a fixed box, whatever the boxes it stands in do to
  /// what they hold, takes its sides as the page has them.
  bool placedByViewport(int node) {
    if (_styles.styleOf(node).position != Kw.fixed) return false;
    var top = node;
    var parent = _arena.flatParent(top);
    while (parent != DocumentArena.noNode && _arena.isElement(parent)) {
      top = parent;
      parent = _arena.flatParent(top);
    }
    return !_vertical(modeOf(top));
  }

  /// The mode of the flow [node] stands in: its parent's, or for a box
  /// positioned against a containing block, that block's.
  int _flowModeOf(int node) {
    final placed = _styles.styleOf(node).position == Kw.absolute;
    final holder = switch (placed) {
      true => containerOf(node),
      false => _arena.flatParent(node),
    };
    if (holder == DocumentArena.noNode || !_arena.isElement(holder)) {
      return Kw.horizontalTb;
    }
    return switch (isRoot(holder)) {
      true => modeOf(holder),
      false => _styles.styleOf(holder).writingMode,
    };
  }

  /// The containing block an absolutely positioned [node] is placed
  /// against, the nearest positioned box above it, or none for the page.
  int containerOf(int node) {
    var holder = _arena.flatParent(node);
    while (holder != DocumentArena.noNode &&
        _arena.isElement(holder) &&
        _arena.tagAtom[holder] != Atoms.html &&
        _styles.styleOf(holder).position == Kw.staticPosition) {
      holder = _arena.flatParent(holder);
    }
    return holder;
  }

  /// How the sides of the box [node] are read in the frame it is laid out
  /// in, which is the frame of the flow it stands in: lines of a flow that
  /// stacks from the left read as those of a turned frame mirrored, except
  /// on a line, which is drawn flipped within its band.
  List<int> _tableOf(int node) => switch (_flowModeOf(node)) {
    Kw.sidewaysLr => counterclockwise,
    Kw.verticalLr when !isOnLine(node) => transposed,
    _ => clockwise,
  };

  /// Whether the blocks of a flow written [mode] stack from the left.
  static bool _stacksFromLeft(int mode) =>
      mode == Kw.verticalLr || mode == Kw.sidewaysLr;

  /// Whether the blocks of the flow [node] stands in stack from the left, as
  /// its own lines are drawn: lines of `vertical-lr` text are flipped within
  /// their band, so a box on one is placed as in a flow stacking from the
  /// right.
  bool _flowStacksFromLeft(int node) => switch (_flowModeOf(node)) {
    Kw.verticalLr => !isOnLine(node),
    final mode => _stacksFromLeft(mode),
  };

  /// The style of [node] with its sides read through [table].
  ComputedStyle turnedBy(int node, List<int> table) {
    final pool = _styles.pool;
    final id = baseStyleId?.call(node) ?? _arena.styleId[node];
    return pool[pool.permuted(id, table)];
  }

  /// The pool id of the style [node] is laid out with before it is turned,
  /// as a cell of a table whose borders collapse has borders of its own;
  /// its cascaded style when `null`.
  int Function(int node)? baseStyleId;

  /// The style of [node] turned for the frame of writing [mode].
  ComputedStyle turned(int node, int mode) => turnedBy(node, switch (mode) {
    Kw.sidewaysLr => counterclockwise,
    Kw.verticalLr => transposed,
    _ => clockwise,
  });

  /// The style what the root [node] holds is laid out against: turned for
  /// a flow writing down, as written for one writing across inside it.
  ComputedStyle innerStyle(int node) {
    final mode = modeOf(node);
    if (_vertical(mode)) return turned(node, mode);
    return _styles.styleOf(node);
  }

  /// Whether the lines of the block [node] are each drawn flipped within
  /// their band: a block that writes `vertical-lr` inside a flow whose lines
  /// run down, on a line or not, as the flow of such a block is drawn
  /// mirrored.
  bool flipsLines(int node) {
    if (!inUse || !_arena.isElement(node)) return false;
    if (isRoot(node)) return mirrors(modeOf(node));
    final own = _styles.styleOf(node).writingMode;
    if (!mirrors(own)) return false;
    return laysOutTurned(node);
  }

  /// Whether [node] is a box that keeps lines of its own in a flow that
  /// lays out turned, and so may write the other way round than that flow.
  bool _holdsLines(int node) {
    if (!inUse || !_arena.isElement(node) || isRoot(node)) return false;
    if (!laysOutTurned(node)) return false;
    final display = _styles.styleOf(node).display;
    return display == Kw.block ||
        display == Kw.inlineBlock ||
        display == Kw.listItem ||
        display == Kw.flowRoot ||
        isOnLine(node) && display != Kw.inline;
  }

  /// Whether what the block [node] holds is mirrored across its content box
  /// before its lines are flipped: its lines stack from the left where the
  /// flow it stands in stacks from the right, or the other way round, as
  /// `vertical-lr` and `sideways-lr` boxes do inside `vertical-rl` lines.
  bool mirrorsContent(int node) {
    if (!_holdsLines(node)) return false;
    final own = _styles.styleOf(node).writingMode;
    return _stacksFromLeft(own) != _flowStacksFromLeft(node);
  }

  /// Whether what the block [node] holds is mirrored along its lines too,
  /// across its content box: its lines run up where those of the flow it
  /// stands in run down, or the other way round, which only `sideways-lr`
  /// does. With [mirrorsContent] that turns the content half a turn.
  bool reversesLines(int node) {
    if (!_holdsLines(node)) return false;
    final own = _styles.styleOf(node).writingMode;
    return (own == Kw.sidewaysLr) != (_flowModeOf(node) == Kw.sidewaysLr);
  }

  /// Whether the lines of [node] run down: it is laid out in the turned
  /// frame of a flow writing vertically.
  bool laysOutTurned(int node) {
    if (!inUse || !_arena.isElement(node)) return false;
    // A block writing across has lines across: in the page's frame, or as
    // the root of a frame of its own.
    final own = _styles.styleOf(node).writingMode;
    if (!_vertical(own) && _arena.tagAtom[node] != Atoms.html) return false;
    if (isRoot(node)) return _vertical(modeOf(node));
    final root = _frameAbove(node).root;
    return root != DocumentArena.noNode && _vertical(modeOf(root));
  }

  /// Whether [node] is laid out in the page's own frame: no root of an
  /// orthogonal flow at or above it, so its laid-out place differs from
  /// where the page shows it by a move alone.
  bool inPageFrame(int node) {
    if (!inUse) return true;
    if (isRoot(node)) return false;
    return _frameAbove(node).root == DocumentArena.noNode;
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
      Kw.inline ||
      Kw.inlineBlock ||
      Kw.inlineFlex ||
      Kw.inlineGrid ||
      Kw.inlineTable => true,
      _ => false,
    };
  }

  /// The root of the turned frame the box of [node] stands in, the nearest
  /// root above it, or none in the page's own frame; and whether [node] or
  /// a box between it and that root stands on a line.
  ({int root, bool onLine}) _frameAbove(int node) {
    var cursor = node;
    var onLine = false;
    while (true) {
      final parent = _arena.flatParent(cursor);
      if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
        return (root: DocumentArena.noNode, onLine: onLine);
      }
      if (!onLine && isOnLine(cursor)) onLine = true;
      if (isRoot(parent)) return (root: parent, onLine: onLine);
      cursor = parent;
    }
  }

  /// Whether [node] starts an orthogonal flow, whose lines run across its
  /// parent's: a block container writing down inside one writing across, or
  /// the other way round, and the root element when the page writes down.
  bool isRoot(int node) {
    if (!inUse || !_arena.isElement(node)) return false;
    final tag = _arena.tagAtom[node];
    if (tag == Atoms.html) return _vertical(modeOf(node));
    final parent = _arena.flatParent(node);
    if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
      return false;
    }
    final style = _styles.styleOf(node);
    final writesDown = _vertical(style.writingMode);
    if (writesDown == _vertical(modeOf(parent))) return false;
    // The body writes as the page does.
    if (tag == Atoms.body && _arena.tagAtom[parent] == Atoms.html) {
      return false;
    }
    final parentStyle = _styles.styleOf(parent);
    // A flex or grid item is a block whatever its display says.
    final blockified = switch (parentStyle.display) {
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      _ => false,
    };
    final container = switch (style.display) {
      Kw.block || Kw.inlineBlock || Kw.listItem || Kw.tableCell => true,
      Kw.table || Kw.inlineTable => true,
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      Kw.inline => blockified,
      _ => false,
    };
    if (!container) return false;
    // Lines across inside a box writing down turn back only where that box
    // is laid out turned.
    return writesDown || laysOutTurned(parent);
  }

  /// Whether the lines of the root [node] stack from the right.
  bool stacksFromRight(int node) => switch (modeOf(node)) {
    Kw.verticalRl || Kw.sidewaysRl => true,
    _ => false,
  };

  /// How the frame of the root [node] stands in its parent's: the turn of
  /// its own writing mode, or for one writing across inside a flow writing
  /// down, that turn undone.
  _Turn _turnOf(int node) {
    final mode = modeOf(node);
    if (_vertical(mode)) return _turnFor(mode, onLine: false);
    final (:root, :onLine) = _frameAbove(node);
    if (root == DocumentArena.noNode) return _Turn.clockwise;
    return switch (_turnFor(modeOf(root), onLine: onLine)) {
      _Turn.clockwise => _Turn.counterclockwise,
      _Turn.counterclockwise => _Turn.clockwise,
      _Turn.diagonal => _Turn.diagonal,
    };
  }

  /// The turn of a flow writing [mode], as a box on its lines sees it with
  /// [onLine], where each line of a mirrored flow is drawn flipped back.
  static _Turn _turnFor(int mode, {required bool onLine}) => switch (mode) {
    Kw.sidewaysLr => _Turn.counterclockwise,
    Kw.verticalLr when !onLine => _Turn.diagonal,
    _ => _Turn.clockwise,
  };

  /// [rect] in the turned frame of the root [node], whose border box is
  /// [width] by [height] as it stands, in the box's own frame.
  ui.Rect toPhysical(int node, ui.Rect rect, double width, double height) =>
      switch (_turnOf(node)) {
        _Turn.diagonal => ui.Rect.fromLTWH(
          rect.top,
          rect.left,
          rect.height,
          rect.width,
        ),
        _Turn.counterclockwise => ui.Rect.fromLTWH(
          rect.top,
          height - rect.right,
          rect.height,
          rect.width,
        ),
        _Turn.clockwise => ui.Rect.fromLTWH(
          width - rect.bottom,
          rect.left,
          rect.height,
          rect.width,
        ),
      };

  /// The scroll offsets [inner], as far as the content of the root [node]
  /// moves in its turned frame, as the frame the box stands in sees them,
  /// where its scroll is applied: the content turns with the frame, so an
  /// offset along its lines becomes one across them.
  ui.Rect outerScroll(int node, ui.Rect inner) => switch (_turnOf(node)) {
    _Turn.diagonal => ui.Rect.fromLTRB(
      inner.top,
      inner.left,
      inner.bottom,
      inner.right,
    ),
    _Turn.counterclockwise => ui.Rect.fromLTRB(
      inner.top,
      -inner.right,
      inner.bottom,
      -inner.left,
    ),
    _Turn.clockwise => ui.Rect.fromLTRB(
      -inner.bottom,
      inner.left,
      -inner.top,
      inner.right,
    ),
  };

  /// [point] in the box's own frame, taken into the turned frame of the
  /// root [node] of [width] by [height].
  ui.Offset toTurned(int node, ui.Offset point, double width, double height) =>
      switch (_turnOf(node)) {
        _Turn.diagonal => ui.Offset(point.dy, point.dx),
        _Turn.counterclockwise => ui.Offset(height - point.dy, point.dx),
        _Turn.clockwise => ui.Offset(point.dy, width - point.dx),
      };

  /// Undoes on [canvas] what turns and flips the box [rect] is drawn
  /// through, about the middle of [rect], so a picture drawn there stands
  /// as the page sees it: the rect to draw it in, as large across as the
  /// page sees the box, or [rect] itself when nothing turned it. The caller
  /// saves and restores the canvas.
  ui.Rect standUp(ui.Canvas canvas, ui.Rect rect) {
    final matrix = canvas.getTransform();
    final a = matrix[0];
    final b = matrix[1];
    final c = matrix[4];
    final d = matrix[5];
    final det = a * d - b * c;
    final turned = a.abs() < 0.5 || d.abs() < 0.5 || a < 0 || d < 0;
    if (det == 0 || !turned) return rect;
    final middle = rect.center;
    final inverse = Float64List.fromList([
      d / det, -b / det, 0, 0, //
      -c / det, a / det, 0, 0, //
      0, 0, 1, 0, //
      0, 0, 0, 1, //
    ]);
    canvas
      ..translate(middle.dx, middle.dy)
      ..transform(inverse)
      ..translate(-middle.dx, -middle.dy);
    return ui.Rect.fromCenter(
      center: middle,
      width: a.abs() * rect.width + c.abs() * rect.height,
      height: b.abs() * rect.width + d.abs() * rect.height,
    );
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
    switch (_turnOf(node)) {
      case _Turn.diagonal:
        canvas.transform(_diagonal);
      case _Turn.counterclockwise:
        canvas
          ..translate(0, height)
          ..rotate(-math.pi / 2);
      case _Turn.clockwise:
        canvas
          ..translate(width, 0)
          ..rotate(math.pi / 2);
    }
  }
}

/// How a turned frame stands in its parent's: a quarter turn either way,
/// or mirrored across its diagonal.
enum _Turn { clockwise, counterclockwise, diagonal }
