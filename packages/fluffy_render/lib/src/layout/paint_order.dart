import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// What the painter and the hit tester agree on about the order boxes are
/// drawn in, after CSS 2.1 Appendix E: which boxes make a stacking context,
/// which are drawn in their stacking context's positioned layer rather than
/// with the flow around them, their `z-index`, and where each node falls in
/// tree order, which breaks ties between boxes of one `z-index`.
final class PaintOrder {
  PaintOrder(this.engine);

  final LayoutEngine engine;

  DocumentArena get _arena => engine.arena;

  late final int _none = _arena.atoms.intern('none');

  Int32List _rank = Int32List(0);
  var _rankVersion = -1;
  var _rankLength = -1;
  var _rankPseudos = -1;

  /// Where [node] falls in the flat tree, a generated `::before` right after
  /// its element and `::after` after the element's children. Worked out
  /// once for every node when the tree has changed since.
  int rank(int node) {
    final arena = _arena;
    final stale =
        _rankVersion != arena.structureVersion ||
        _rankLength != arena.length ||
        _rankPseudos != arena.pseudoNodes.length;
    if (stale) _rebuildRanks();
    if (node < 0 || node >= _rank.length) return 0;
    return _rank[node];
  }

  void _rebuildRanks() {
    final arena = _arena;
    final length = arena.length;
    if (_rank.length < length) _rank = Int32List(length + (length >> 2) + 16);
    _rankVersion = arena.structureVersion;
    _rankLength = length;
    _rankPseudos = arena.pseudoNodes.length;
    if (length == 0) return;
    final pseudos = arena.pseudoNodes.isNotEmpty;
    var counter = 0;
    const root = 0;
    var node = root;
    while (true) {
      _rank[node] = counter++;
      if (pseudos) {
        final before = arena.pseudoOf(node, before: true);
        if (before != DocumentArena.noNode) _rank[before] = counter++;
      }
      final child = arena.flatFirstChild(node);
      if (child != DocumentArena.noNode) {
        node = child;
        continue;
      }
      // Up until a node with a next sibling, closing each node passed.
      while (true) {
        if (pseudos) {
          final after = arena.pseudoOf(node, before: false);
          if (after != DocumentArena.noNode) _rank[after] = counter++;
        }
        if (node == root) return;
        final next = arena.flatNextSibling(node);
        if (next != DocumentArena.noNode) {
          node = next;
          break;
        }
        node = arena.flatParent(node);
        if (node == DocumentArena.noNode) return;
      }
    }
  }

  /// Whether [node] is drawn in the positioned layer of its stacking
  /// context, ordered by `z-index` and tree order, instead of with the
  /// in-flow boxes around it: a positioned box, or one that makes a
  /// stacking context of its own.
  bool isLayer(int node, ComputedStyle style) =>
      style.position != Kw.staticPosition || isStackingContext(node, style);

  /// Whether [node] makes a stacking context: what it holds is drawn
  /// together, at its own `z-index`, and nothing outside comes between.
  bool isStackingContext(int node, ComputedStyle style) {
    final position = style.position;
    if (position == Kw.fixed || position == Kw.sticky) return true;
    if (style.kindOf(Prop.zIndex) == ValueKind.number && _zApplies(node)) {
      return true;
    }
    if (style.opacity < 1) return true;
    if (_set(style, Prop.transform)) return true;
    if (_set(style, Prop.translate) ||
        _set(style, Prop.rotate) ||
        _set(style, Prop.scale)) {
      return true;
    }
    if (_set(style, Prop.filter) || _set(style, Prop.backdropFilter)) {
      return true;
    }
    if (_set(style, Prop.clipPath) || _set(style, Prop.maskImage)) return true;
    return engine.animated.of(node) != null;
  }

  /// The `z-index` [node] is stacked by: its own where it applies, to a
  /// positioned box or a flex or grid item, and 0 otherwise.
  int zIndex(int node, ComputedStyle style) {
    if (style.kindOf(Prop.zIndex) != ValueKind.number) return 0;
    if (!_zApplies(node)) return 0;
    return style.numberOf(Prop.zIndex).toInt();
  }

  bool _zApplies(int node) {
    if (engine.style(node).position != Kw.staticPosition) return true;
    final parent = _arena.flatParent(node);
    if (parent == DocumentArena.noNode) return false;
    return switch (engine.style(parent).display) {
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      _ => false,
    };
  }

  /// Whether a property kept as written, such as `transform`, holds
  /// anything but `none`.
  bool _set(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    return atom >= 0 && atom != _none;
  }
}
