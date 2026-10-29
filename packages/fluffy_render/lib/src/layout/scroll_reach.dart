import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/used_style.dart';

/// How far the content of a box reaches as `scrollWidth` and `scrollHeight`
/// count it for a box that does not scroll, such as `body`: what it holds in
/// flow, and the out-of-flow boxes whose containing block is it or lies
/// inside it. A box placed against a containing block further up is part of
/// that block's scrollable overflow, and of none of the boxes between.
final class ScrollReach {
  ScrollReach(this.engine);

  final LayoutEngine engine;

  DocumentArena get _arena => engine.arena;

  /// The right and bottom edges of what [node] holds, from its border box's
  /// top left.
  ({double right, double bottom}) of(int node) {
    final store = engine.store;
    var right = store.flowRight[node];
    var bottom = store.flowBottom[node];
    if (store.outOfFlow.isEmpty) return (right: right, bottom: bottom);
    final origin = engine.borderBoxInDocument(node);
    final used = UsedStyle(engine);
    for (final boxes in store.outOfFlow.values) {
      for (final box in boxes) {
        if (!_arena.isElement(box) || !_isInside(box, node)) continue;
        if (engine.style(box).position == Kw.fixed) continue;
        final container = used.containerOf(box);
        if (container == DocumentArena.noNode) continue;
        final held = container == node || _isInside(container, node);
        if (!held) continue;
        // A containing block that clips shows nothing past its own edge.
        if (container != node && engine.style(container).clipsContent) {
          continue;
        }
        final rect = engine.borderBoxInDocument(box);
        right = math.max(
          right,
          rect.left -
              origin.left +
              math.max(rect.width, store.overflowRight[box]),
        );
        bottom = math.max(
          bottom,
          rect.top -
              origin.top +
              math.max(rect.height, store.overflowBottom[box]),
        );
      }
    }
    return (right: right, bottom: bottom);
  }

  /// Whether [node] is a flat descendant of [ancestor].
  bool _isInside(int node, int ancestor) {
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode) {
      if (cursor == ancestor) return true;
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }
}
