import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// How an anchored box follows its default anchor when a box between the
/// two scrolls: the scroll boxes between, the axes it is placed against
/// the anchor in, and how far those boxes were scrolled when it was laid
/// out.
final class AnchorScrollLink {
  AnchorScrollLink({
    required this.anchor,
    required this.scrollers,
    required this.followsX,
    required this.followsY,
    required this.scrolledX,
    required this.scrolledY,
    required this.relayout,
    required this.hidesWithAnchor,
  });

  final int anchor;
  final List<int> scrollers;
  final bool followsX;
  final bool followsY;
  final double scrolledX;
  final double scrolledY;

  /// Whether a scroll may change which position the box takes, so it is
  /// laid out again rather than only moved.
  final bool relayout;

  /// Whether the box is hidden while its anchor is scrolled out of view
  /// (`position-visibility: anchors-visible`).
  final bool hidesWithAnchor;
}

/// Anchored boxes that follow their anchors through scroll boxes between
/// them, and the boxes `position-visibility` hides. A scroll moves such a
/// box by the distance its anchor moved, through its position offset, so
/// it is painted, hit and measured in its new place without a layout.
final class AnchorScrolls {
  AnchorScrolls(this._engine);

  final LayoutEngine _engine;

  final Map<int, AnchorScrollLink> _links = {};
  final Map<int, Set<int>> _byScroller = {};

  /// Anchored boxes hidden now, which are neither painted nor hit.
  final Set<int> hidden = {};

  /// Fixed boxes that scroll with the page and may take another position
  /// when the view moves over it.
  final Set<int> _pageFollowers = {};

  /// Forgets the boxes from [first] on, whose nodes the document dropped
  /// ([DocumentArena.truncate]).
  void forgetFrom(int first) {
    _links.removeWhere((node, _) => node >= first);
    _byScroller.removeWhere((node, _) => node >= first);
    for (final followers in _byScroller.values) {
      followers.removeWhere((node) => node >= first);
    }
    hidden.removeWhere((node) => node >= first);
    _pageFollowers.removeWhere((node) => node >= first);
  }

  /// Whether any box picks its position by where the page is scrolled to.
  bool get followsPage => _pageFollowers.isNotEmpty;

  /// Records that [node], just laid out, picks its position by the view.
  void followPage(int node) => _pageFollowers.add(node);

  /// Marks the boxes that pick their position by the view for layout, as
  /// the page scrolled.
  void pageMoved() {
    for (final node in _pageFollowers) {
      _engine.arena.markDirty(node, DirtyFlags.layout);
    }
  }

  /// Whether any box follows a scroll box.
  bool get isEmpty => _byScroller.isEmpty;

  /// The scroll boxes between [anchor] and [container], the containing
  /// block of a box placed against it, innermost first.
  List<int> scrollersBetween(int anchor, int container) {
    final arena = _engine.arena;
    final holders = <int>{};
    var cursor = container;
    while (cursor != DocumentArena.noNode) {
      holders.add(cursor);
      cursor = arena.flatParent(cursor);
    }
    final root = _engine.rootElement();
    final scrollers = <int>[];
    cursor = arena.flatParent(anchor);
    while (cursor != DocumentArena.noNode && !holders.contains(cursor)) {
      if (!arena.isElement(cursor)) break;
      final tag = arena.tagAtom[cursor];
      final isPage = cursor == root || tag == Atoms.body || tag == Atoms.html;
      if (!isPage && _engine.style(cursor).isScrollContainer) {
        scrollers.add(cursor);
      }
      cursor = arena.flatParent(cursor);
    }
    return scrollers;
  }

  /// How far [scrollers] are scrolled together.
  ui.Offset scrolled(List<int> scrollers) {
    var x = 0.0;
    var y = 0.0;
    for (final scroller in scrollers) {
      final offset = _engine.scrollOf(scroller);
      x += offset.dx;
      y += offset.dy;
    }
    return ui.Offset(x, y);
  }

  /// Records how [node], just laid out, follows its anchor, and whether it
  /// is hidden; [link] is `null` when it follows none.
  void record(int node, AnchorScrollLink? link, {required bool hide}) {
    forget(node);
    if (hide) hidden.add(node);
    if (link == null) return;
    _links[node] = link;
    for (final scroller in link.scrollers) {
      (_byScroller[scroller] ??= {}).add(node);
    }
    if (link.hidesWithAnchor && _anchorClipped(link)) hidden.add(node);
  }

  /// Forgets what was recorded of [node].
  void forget(int node) {
    hidden.remove(node);
    _pageFollowers.remove(node);
    final link = _links.remove(node);
    if (link == null) return;
    for (final scroller in link.scrollers) {
      final followers = _byScroller[scroller];
      if (followers == null) continue;
      followers.remove(node);
      if (followers.isEmpty) _byScroller.remove(scroller);
    }
  }

  /// Moves the boxes that follow anchors inside [scroller], which just
  /// scrolled, or marks them for layout when the scroll may change where
  /// they go.
  void scrollerMoved(int scroller) {
    final followers = _byScroller[scroller];
    if (followers == null) return;
    final store = _engine.store;
    for (final node in followers) {
      final link = _links[node];
      if (link == null) continue;
      if (link.relayout) {
        _engine.arena.markDirty(node, DirtyFlags.layout);
        continue;
      }
      final now = scrolled(link.scrollers);
      if (link.followsX) store.offsetX[node] = link.scrolledX - now.dx;
      if (link.followsY) store.offsetY[node] = link.scrolledY - now.dy;
      if (!link.hidesWithAnchor) continue;
      switch (_anchorClipped(link)) {
        case true:
          hidden.add(node);
        case false:
          hidden.remove(node);
      }
    }
  }

  /// Whether a scroll box between has scrolled the anchor of [link] fully
  /// out of its view.
  bool _anchorClipped(AnchorScrollLink link) {
    final anchor = _engine.borderBoxInDocument(link.anchor);
    for (final scroller in link.scrollers) {
      final box = _engine.borderBoxInDocument(scroller);
      final metrics = BoxMetrics(
        _engine.style(scroller),
        box.width,
        _engine.units,
      );
      final view = ui.Rect.fromLTRB(
        box.left + metrics.borderLeft,
        box.top + metrics.borderTop,
        box.right - metrics.borderRight,
        box.bottom - metrics.borderBottom,
      );
      final overlaps =
          anchor.left < view.right &&
          anchor.right > view.left &&
          anchor.top < view.bottom &&
          anchor.bottom > view.top;
      if (!overlaps) return true;
    }
    return false;
  }
}
