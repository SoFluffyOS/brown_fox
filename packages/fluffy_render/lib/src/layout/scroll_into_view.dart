import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/used_style.dart';

/// Where `scrollIntoView` puts an element along one axis of a scroll
/// container: against the axis' start or end, in its middle, or against the
/// nearer edge only when it is not in view.
enum ScrollAlign {
  start,
  center,
  end,
  nearest;

  /// The alignment [value] names, `block` and `inline` as a script writes
  /// them, or [fallback].
  static ScrollAlign parse(String? value, ScrollAlign fallback) =>
      switch (value) {
        'start' => start,
        'center' => center,
        'end' => end,
        'nearest' => nearest,
        _ => fallback,
      };
}

/// The scrolls `scrollIntoView` makes in the scroll containers around an
/// element, as Chrome makes them: each container, the innermost first,
/// brings the element's box into its scrollport, aligned along its own block
/// and inline axes as it writes them, and the box moves as far as that
/// container could scroll before the next one looks at it. The page itself
/// is left to the caller.
final class ScrollIntoView {
  ScrollIntoView(this.engine);

  final LayoutEngine engine;

  DocumentArena get _arena => engine.arena;

  /// The scroll offset each container around [node] takes, innermost
  /// first, and where [box], the element's box in the document, stands
  /// once they all have; nothing is scrolled.
  ({List<({int node, ui.Offset scroll})> steps, ui.Rect box}) plan(
    int node,
    ui.Rect box, {
    required ScrollAlign block,
    required ScrollAlign inline,
  }) {
    final steps = <({int node, ui.Offset scroll})>[];
    var target = box;
    final used = UsedStyle(engine);
    var cursor = node;
    while (true) {
      final container = used.containerOf(cursor);
      if (container == DocumentArena.noNode || !_arena.isElement(container)) {
        break;
      }
      final tag = _arena.tagAtom[container];
      if (tag == Atoms.html || tag == Atoms.body) break;
      final style = engine.style(container);
      if (style.isScrollContainer) {
        final from = engine.scrollOf(container);
        final wanted = from + _delta(container, style, target, block, inline);
        final range = engine.scrollRange(container);
        final to = ui.Offset(
          wanted.dx.clamp(range.left, range.right),
          wanted.dy.clamp(range.top, range.bottom),
        );
        if (to != from) steps.add((node: container, scroll: to));
        target = target.shift(from - to);
      }
      cursor = container;
    }
    return (steps: steps, box: target);
  }

  /// How far the scroller [node] of [style] scrolls to bring [target] into
  /// its scrollport, its padding box.
  ui.Offset _delta(
    int node,
    ComputedStyle style,
    ui.Rect target,
    ScrollAlign block,
    ScrollAlign inline,
  ) {
    final frame = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(style, frame.width, engine.units);
    final view = ui.Rect.fromLTRB(
      frame.left + metrics.borderLeft,
      frame.top + metrics.borderTop,
      frame.right - metrics.borderRight,
      frame.bottom - metrics.borderBottom,
    );
    final rtl = style.keywordOf(Prop.direction) == Kw.rtl;
    // Which alignment goes across and down, and whether each axis starts
    // at its left or top edge.
    final (across, down, leftStart, topStart) = switch (style.writingMode) {
      Kw.verticalRl || Kw.sidewaysRl => (block, inline, false, !rtl),
      Kw.verticalLr => (block, inline, true, !rtl),
      Kw.sidewaysLr => (block, inline, true, rtl),
      _ => (inline, block, !rtl, true),
    };
    return ui.Offset(
      _along(
        across,
        leftStart,
        target.left,
        target.right,
        view.left,
        view.right,
      ),
      _along(down, topStart, target.top, target.bottom, view.top, view.bottom),
    );
  }

  /// How far a scroll along one axis moves to align the box from [low] to
  /// [high] in the view from [viewLow] to [viewHigh] as [align] says, the
  /// axis starting at its low end when [lowStart].
  static double _along(
    ScrollAlign align,
    bool lowStart,
    double low,
    double high,
    double viewLow,
    double viewHigh,
  ) {
    final toLow = low - viewLow;
    final toHigh = high - viewHigh;
    switch (align) {
      case ScrollAlign.center:
        return (low + high) / 2 - (viewLow + viewHigh) / 2;
      case ScrollAlign.start:
        return switch (lowStart) {
          true => toLow,
          false => toHigh,
        };
      case ScrollAlign.end:
        return switch (lowStart) {
          true => toHigh,
          false => toLow,
        };
      case ScrollAlign.nearest:
        final inside = low >= viewLow && high <= viewHigh;
        final covers = low <= viewLow && high >= viewHigh;
        if (inside || covers) return 0;
        // A box smaller than the view comes in against the edge it is past,
        // a larger one against the other.
        final smaller = high - low <= viewHigh - viewLow;
        final pastLow = low < viewLow;
        return switch (smaller == pastLow) {
          true => toLow,
          false => toHigh,
        };
    }
  }
}
