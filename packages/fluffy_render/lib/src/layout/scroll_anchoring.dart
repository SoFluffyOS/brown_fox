import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// Keeps what a scrolled box shows in place when layout moves it, as
/// Chrome's scroll anchoring does: before layout each box scrolled away from
/// its start picks an anchor, the first box in it that is in view whole, or
/// the innermost of those partly in view, and after layout the box scrolls
/// by as far as its anchor moved.
final class ScrollAnchoring {
  ScrollAnchoring(this.engine);

  final LayoutEngine engine;

  final List<(int, int, double)> _held = [];

  /// Picks the anchor of each scrolled box, from the layout as it stands.
  void hold() {
    _held.clear();
    final arena = engine.arena;
    for (final MapEntry(key: scroller, value: offset)
        in engine.scrollOffsets.entries) {
      if (offset.dy <= 0 || scroller >= arena.length) continue;
      if (!arena.isElement(scroller) || !arena.isConnected(scroller)) continue;
      // Content estimated rather than laid out moves when layout reaches it,
      // which is no move of the page's own.
      if (engine.deferral.isPartial(scroller)) continue;
      final view = _view(scroller);
      final anchor = _anchorIn(scroller, view);
      if (anchor == DocumentArena.noNode) continue;
      _held.add((scroller, anchor, _top(anchor) - view.top));
    }
  }

  /// Scrolls each box by as far as its anchor moved in layout.
  void restore() {
    final arena = engine.arena;
    for (final (scroller, anchor, before) in _held) {
      if (scroller >= arena.length || anchor >= arena.length) continue;
      if (!arena.isConnected(scroller) || !arena.isConnected(anchor)) continue;
      if (engine.style(anchor).isDisplayNone) continue;
      final moved = _top(anchor) - _view(scroller).top - before;
      if (moved.abs() < 0.01) continue;
      final scroll = engine.scrollOf(scroller);
      engine.setScroll(scroller, scroll.dx, scroll.dy + moved);
    }
    _held.clear();
  }

  double _top(int node) => engine.borderBoxInDocument(node).top;

  /// The padding box of [scroller], where its content is in view.
  ui.Rect _view(int scroller) {
    final box = engine.borderBoxInDocument(scroller);
    final metrics = BoxMetrics(engine.style(scroller), box.width, engine.units);
    return ui.Rect.fromLTRB(
      box.left + metrics.borderLeft,
      box.top + metrics.borderTop,
      box.right - metrics.borderRight,
      box.bottom - metrics.borderBottom,
    );
  }

  int _anchorIn(int parent, ui.Rect view) {
    final arena = engine.arena;
    var child = arena.flatFirstChild(parent);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) && !engine.style(child).isDisplayNone) {
        final box = engine.borderBoxInDocument(child);
        final hasRoom = box.width > 0 && box.height > 0;
        final seen = hasRoom && box.overlaps(view);
        if (seen) {
          final whole = box.top >= view.top && box.bottom <= view.bottom;
          if (whole) return child;
          final inner = _anchorIn(child, view);
          if (inner != DocumentArena.noNode) return inner;
          return child;
        }
      }
      child = arena.flatNextSibling(child);
    }
    return DocumentArena.noNode;
  }
}
