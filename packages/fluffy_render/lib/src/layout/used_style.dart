import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// The used values of the lengths `getComputedStyle` resolves against
/// layout, where the computed value is `auto` or a percentage: margins and
/// paddings of a box, and the offsets of a positioned one. Everything is read
/// off boxes that are laid out; nothing is laid out here.
final class UsedStyle {
  UsedStyle(this.engine);

  final LayoutEngine engine;

  DocumentArena get _arena => engine.arena;

  /// The used value of [prop] of the element [node] in pixels, or `null`
  /// when it is not a box with one: it is not rendered, or it is an inline
  /// that wraps text, whose margins and paddings are what was written.
  double? length(int node, int prop) {
    if (node < 0 || node >= _arena.length || !_arena.isElement(node)) {
      return null;
    }
    if (!_rendered(node)) return null;
    final style = engine.style(node);
    if (!_makesBox(node, style)) return null;
    switch (prop) {
      case Prop.marginTop ||
          Prop.marginRight ||
          Prop.marginBottom ||
          Prop.marginLeft:
        return _margin(node, style, prop);
      case Prop.paddingTop ||
          Prop.paddingRight ||
          Prop.paddingBottom ||
          Prop.paddingLeft:
        return _padding(node, style, prop);
      case Prop.top || Prop.right || Prop.bottom || Prop.left:
        return _inset(node, style, prop);
    }
    return null;
  }

  /// The box whose size [node]'s offsets and percentages resolve against:
  /// the one that places it when positioned out of flow, else the block
  /// around it; [DocumentArena.noNode] when that is the viewport.
  int containerOf(int node) {
    if (node < 0 || node >= _arena.length || !_arena.isElement(node)) {
      return DocumentArena.noNode;
    }
    final style = engine.style(node);
    final isOutOfFlow =
        style.position == Kw.absolute || style.position == Kw.fixed;
    if (!isOutOfFlow) return _blockParent(node);
    if (style.position == Kw.fixed) return engine.fixedContainerOf(node);
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final ancestor = engine.style(cursor);
      if (ancestor.position != Kw.staticPosition ||
          engine.paintOrder.containsOutOfFlow(cursor, ancestor)) {
        return cursor;
      }
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// Whether [node] is rendered and laid out as a box of its own.
  bool makesBox(int node) {
    if (node < 0 || node >= _arena.length || !_arena.isElement(node)) {
      return false;
    }
    return _rendered(node) && _makesBox(node, engine.style(node));
  }

  bool _rendered(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (_arena.tagAtom[cursor] == Atoms.document) return true;
      if (_arena.isElement(cursor) && engine.style(cursor).isDisplayNone) {
        return false;
      }
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }

  /// Whether [node] is a box rather than an inline that only holds text and
  /// boxes: `getComputedStyle` reads a box's lengths off its layout, an
  /// inline's off what was written.
  bool _makesBox(int node, ComputedStyle style) {
    if (style.display == Kw.contents) return false;
    if (style.display != Kw.inline) return true;
    return engine.measureReplaced(node, style) != null;
  }

  /// The nearest ancestor of [node] that makes a block-level container for
  /// it: inline boxes pass their content up to the box around them.
  int _blockParent(int node) {
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final display = engine.style(cursor).display;
      if (display != Kw.inline && display != Kw.contents) return cursor;
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// The containing block of the positioned box [node]: its padding box in
  /// document coordinates, or the viewport.
  ({double left, double top, double width, double height}) _positionedBlock(
    int node,
    ComputedStyle style,
  ) {
    if (style.position != Kw.fixed) {
      var cursor = _arena.flatParent(node);
      while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
        final ancestor = engine.style(cursor);
        final places =
            ancestor.position != Kw.staticPosition ||
            engine.paintOrder.containsOutOfFlow(cursor, ancestor);
        if (places) return _paddingBox(cursor, ancestor);
        cursor = _arena.flatParent(cursor);
      }
    } else {
      final holder = engine.fixedContainerOf(node);
      if (holder != DocumentArena.noNode) {
        return _paddingBox(holder, engine.style(holder));
      }
    }
    return (
      left: 0,
      top: 0,
      width: engine.viewportWidth,
      height: engine.viewportHeight,
    );
  }

  ({double left, double top, double width, double height}) _paddingBox(
    int node,
    ComputedStyle style,
  ) {
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(style, box.width, engine.units);
    return (
      left: box.left + metrics.borderLeft,
      top: box.top + metrics.borderTop,
      width: math.max(0, box.width - metrics.borderLeft - metrics.borderRight),
      height: math.max(
        0,
        box.height - metrics.borderTop - metrics.borderBottom,
      ),
    );
  }

  /// The width percentages of [node]'s margins and paddings resolve
  /// against: its containing block's.
  double _percentBasis(int node, ComputedStyle style) {
    final isOutOfFlow =
        style.position == Kw.absolute || style.position == Kw.fixed;
    if (isOutOfFlow) return _positionedBlock(node, style).width;
    final parent = _blockParent(node);
    if (parent == DocumentArena.noNode) return engine.viewportWidth;
    return _contentBox(parent).width;
  }

  ({double width, double height}) _contentBox(int node) {
    final width = engine.width(node);
    final metrics = BoxMetrics(engine.style(node), width, engine.units);
    return (
      width: math.max(0.0, width - metrics.extraWidth),
      height: math.max(0.0, engine.height(node) - metrics.extraHeight),
    );
  }

  double _padding(int node, ComputedStyle style, int prop) {
    final metrics = BoxMetrics(style, _percentBasis(node, style), engine.units);
    return switch (prop) {
      Prop.paddingTop => metrics.paddingTop,
      Prop.paddingRight => metrics.paddingRight,
      Prop.paddingBottom => metrics.paddingBottom,
      _ => metrics.paddingLeft,
    };
  }

  double _margin(int node, ComputedStyle style, int prop) {
    final metrics = BoxMetrics(style, _percentBasis(node, style), engine.units);
    final isAuto = style.isAuto(prop);
    if (!isAuto) {
      return switch (prop) {
        Prop.marginTop => metrics.marginTop,
        Prop.marginRight => metrics.marginRight,
        Prop.marginBottom => metrics.marginBottom,
        _ => metrics.marginLeft,
      };
    }
    final parent = _blockParent(node);
    final parentDisplay = switch (parent == DocumentArena.noNode) {
      true => Kw.block,
      false => engine.style(parent).display,
    };
    switch (parentDisplay) {
      case Kw.grid || Kw.inlineGrid:
        // Chrome reads an item's automatic margins as zero.
        return 0;
      case Kw.flex || Kw.inlineFlex:
        final used = engine.store.autoMargins[node];
        if (used == null) return 0;
        return engine.units.truncate(switch (prop) {
          Prop.marginTop => used[0],
          Prop.marginRight => used[1],
          Prop.marginBottom => used[2],
          _ => used[3],
        });
    }
    final isFloating = style.isFloat;
    if (isFloating) return 0;
    switch (prop) {
      case Prop.marginLeft:
        return engine.store.marginLeft[node];
      case Prop.marginRight:
        return engine.store.marginRight[node];
    }
    final isOutOfFlow =
        style.position == Kw.absolute || style.position == Kw.fixed;
    if (!isOutOfFlow) return 0;
    return _outOfFlowVerticalMargin(node, style, metrics);
  }

  /// The automatic vertical margins of an out-of-flow box share what is left
  /// between its two offsets, and are zero when one is `auto`.
  double _outOfFlowVerticalMargin(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
  ) {
    final block = _positionedBlock(node, style);
    if (style.isAuto(Prop.top) || style.isAuto(Prop.bottom)) return 0;
    final top = style.lengthOf(Prop.top, block.height);
    final bottom = style.lengthOf(Prop.bottom, block.height);
    final fixedTop = switch (metrics.autoMarginTop) {
      true => 0.0,
      false => metrics.marginTop,
    };
    final fixedBottom = switch (metrics.autoMarginBottom) {
      true => 0.0,
      false => metrics.marginBottom,
    };
    final spare = math.max(
      0.0,
      block.height -
          top -
          bottom -
          fixedTop -
          fixedBottom -
          engine.height(node),
    );
    final bothAuto = metrics.autoMarginTop && metrics.autoMarginBottom;
    return switch (bothAuto) {
      true => engine.units.truncate(spare / 2),
      false => engine.units.truncate(spare),
    };
  }

  double _inset(int node, ComputedStyle style, int prop) {
    final isHorizontal = prop == Prop.left || prop == Prop.right;
    switch (style.position) {
      case Kw.relative:
        return _relativeInset(node, style, prop, isHorizontal);
      case Kw.sticky:
        return _stickyInset(node, style, prop, isHorizontal);
    }
    return _outOfFlowInset(node, style, prop, isHorizontal);
  }

  double _resolve(ComputedStyle style, int prop, double basis) =>
      engine.units.truncate(style.lengthOf(prop, basis));

  double _relativeInset(
    int node,
    ComputedStyle style,
    int prop,
    bool isHorizontal,
  ) {
    final parent = _blockParent(node);
    final basis = switch (parent == DocumentArena.noNode) {
      true => switch (isHorizontal) {
        true => engine.viewportWidth,
        false => engine.viewportHeight,
      },
      false => switch (isHorizontal) {
        true => _contentBox(parent).width,
        false => _contentBox(parent).height,
      },
    };
    if (!style.isAuto(prop)) return _resolve(style, prop, basis);
    final opposite = switch (prop) {
      Prop.left => Prop.right,
      Prop.right => Prop.left,
      Prop.top => Prop.bottom,
      _ => Prop.top,
    };
    if (style.isAuto(opposite)) return 0;
    final value = -_resolve(style, opposite, basis);
    return switch (value == 0) {
      true => 0,
      false => value,
    };
  }

  /// A sticky box's percentages resolve against its scrollport, which
  /// the nearest scroll container is.
  double _stickyInset(
    int node,
    ComputedStyle style,
    int prop,
    bool isHorizontal,
  ) {
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (engine.style(cursor).isScrollContainer) {
        final box = _contentBox(cursor);
        return _resolve(style, prop, switch (isHorizontal) {
          true => box.width,
          false => box.height,
        });
      }
      cursor = _arena.flatParent(cursor);
    }
    return _resolve(style, prop, switch (isHorizontal) {
      true => engine.viewportWidth,
      false => engine.viewportHeight,
    });
  }

  double _outOfFlowInset(
    int node,
    ComputedStyle style,
    int prop,
    bool isHorizontal,
  ) {
    final block = _positionedBlock(node, style);
    final basis = switch (isHorizontal) {
      true => block.width,
      false => block.height,
    };
    if (!style.isAuto(prop)) return _resolve(style, prop, basis);
    final box = engine.borderBoxInDocument(node);
    final marginLeft = _margin(node, style, Prop.marginLeft);
    final marginRight = _margin(node, style, Prop.marginRight);
    final marginTop = _margin(node, style, Prop.marginTop);
    final marginBottom = _margin(node, style, Prop.marginBottom);
    final left = box.left - marginLeft - block.left;
    final top = box.top - marginTop - block.top;
    final outerWidth = box.width + marginLeft + marginRight;
    final outerHeight = box.height + marginTop + marginBottom;
    final value = switch (prop) {
      Prop.left => left,
      Prop.top => top,
      Prop.right => block.width - (left + outerWidth),
      _ => block.height - (top + outerHeight),
    };
    return engine.units.truncate(value);
  }
}
