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

  /// Where the ranks of the top layer begin, past the tree order of any
  /// document: its elements are ordered by when they were added.
  static const int topLayerRank = 1 << 30;

  Int32List _rank = Int32List(0);
  var _rankVersion = -1;
  var _rankLength = -1;
  var _rankPseudos = -1;

  /// Where [node] falls in the flat tree, a generated `::before` right after
  /// its element and `::after` after the element's children: from node
  /// indices while they are in pre-order, else worked out once for every
  /// node when the tree has changed since.
  int rank(int node) {
    final arena = _arena;
    if (arena.topLayer.isNotEmpty) {
      final index = arena.topLayer.indexOf(node);
      if (index >= 0) return topLayerRank + index;
    }
    // While nodes are in pre-order, their indices give the order at once,
    // and a generated box sits by its element.
    if (arena.isLinear && arena.shadow.isEmpty) {
      return switch (arena.tagAtom[node]) {
        Atoms.pseudoBefore => arena.parentIdx[node] * 2 + 1,
        Atoms.pseudoAfter => _afterRank(arena.parentIdx[node]),
        _ => node * 2,
      };
    }
    final stale =
        _rankVersion != arena.structureVersion ||
        _rankLength != arena.length ||
        _rankPseudos != arena.pseudoNodes.length;
    if (stale) _rebuildRanks();
    if (node < 0 || node >= _rank.length) return 0;
    return _rank[node];
  }

  int _afterRank(int element) {
    if (element < 0) return 0;
    return (element + _arena.subtreeSize[element] - 1) * 2 + 1;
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
    if (style.kindOf(Prop.zIndex) == ValueKind.number && _zApplies(node)) {
      return true;
    }
    if (_styleStacks(node, style)) return true;
    return engine.animated.of(node) != null;
  }

  /// Per style, whether it makes a stacking context by itself: 0 not yet
  /// known, else [_no], [_yes] or [_ifBox]. Painting asks for every box of
  /// every frame, and boxes share a handful of styles.
  Uint8List _known = Uint8List(0);

  bool _styleStacks(int node, ComputedStyle style) {
    final id = _arena.styleId[node];
    final pooled =
        id >= 0 &&
        id < engine.styles.pool.length &&
        identical(engine.styles.pool[id], style);
    if (!pooled) return _applies(node, style, _stacksAlone(style));
    if (id >= _known.length) {
      _known = Uint8List(id + (id >> 1) + 64)
        ..setRange(0, _known.length, _known);
    }
    var known = _known[id];
    if (known == 0) known = _known[id] = _stacksAlone(style);
    return _applies(node, style, known);
  }

  /// What a per-style answer means for [node]: [_no], [_yes], or [_ifBox]
  /// for a box the transform properties act on
  /// ([LayoutEngine.transformsBox]), not an inline box that wraps text.
  bool _applies(int node, ComputedStyle style, int known) => switch (known) {
    _yes => true,
    _ifBox => engine.transformsBox(node, style),
    _ => false,
  };

  static const int _no = 1;
  static const int _yes = 2;
  static const int _ifBox = 3;

  /// Whether [style] makes a stacking context: [_yes] for any box, [_ifBox]
  /// only through a transform, a perspective, a shared 3D space,
  /// containment or the `will-change` of those, which an inline box that
  /// wraps text ignores.
  int _stacksAlone(ComputedStyle style) {
    final position = style.position;
    if (position == Kw.fixed || position == Kw.sticky) return _yes;
    if (style.opacity < 1) return _yes;
    if (_set(style, Prop.filter) || _set(style, Prop.backdropFilter)) {
      return _yes;
    }
    if (_set(style, Prop.clipPath) || _set(style, Prop.maskImage)) return _yes;
    if (_stacksBy(style, Prop.isolation) == _yes) return _yes;
    if (_stacksBy(style, Prop.mixBlendMode) == _yes) return _yes;
    final willChange = _stacksBy(style, Prop.willChange);
    if (willChange == _yes) return _yes;
    if (_transformed(style) || willChange == _ifBox) return _ifBox;
    return _stacksBy(style, Prop.contain);
  }

  /// Whether [style] sets a transform, a perspective for its children or a
  /// 3D space it shares with them.
  bool _transformed(ComputedStyle style) =>
      _set(style, Prop.transform) ||
      _set(style, Prop.translate) ||
      _set(style, Prop.rotate) ||
      _set(style, Prop.scale) ||
      style.kindOf(Prop.perspective) == ValueKind.length ||
      style.keywordOf(Prop.transformStyle) == Kw.preserve3d;

  /// The `z-index` [node] is stacked by: its own where it applies, to a
  /// positioned box or a flex or grid item, and 0 otherwise.
  int zIndex(int node, ComputedStyle style) {
    if (style.kindOf(Prop.zIndex) != ValueKind.number) return 0;
    if (_arena.topLayer.isNotEmpty && _arena.topLayer.contains(node)) return 0;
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

  final Map<int, int> _stacking = {};

  /// Whether the value of [prop] in [style], kept as written, makes a
  /// stacking context ([_no], [_yes] or [_ifBox]): `isolation: isolate`, a
  /// `mix-blend-mode` other than `normal`, a `will-change` naming a
  /// property that makes one, and `contain` with paint or layout
  /// containment, which only boxes have. Decided once per value.
  int _stacksBy(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return _no;
    final key = atom * 4 + (prop - Prop.isolation);
    if (_stacking[key] case final known?) return known;
    final words = _words(atom);
    final stacks = switch (prop) {
      Prop.isolation => _yesIf(words.contains('isolate')),
      Prop.mixBlendMode => _yesIf(!words.contains('normal')),
      Prop.willChange => _by(words, _willChangeStacking, _willChangeOnBoxes),
      _ => _by(words, const {}, _containStacking),
    };
    return _stacking[key] = stacks;
  }

  static int _yesIf(bool yes) => switch (yes) {
    true => _yes,
    false => _no,
  };

  /// [_yes] when [words] name one of [any], else [_ifBox] when they name one
  /// of [boxes], else [_no].
  static int _by(Set<String> words, Set<String> any, Set<String> boxes) {
    if (words.any(any.contains)) return _yes;
    if (words.any(boxes.contains)) return _ifBox;
    return _no;
  }

  Set<String> _words(int atom) => _arena.atoms
      .resolve(atom)
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((word) => word.isNotEmpty)
      .toSet();

  static const Set<String> _willChangeStacking = {
    'opacity',
    'filter',
    'backdrop-filter',
    'clip-path',
    'mask',
    'mask-image',
    'isolation',
    'mix-blend-mode',
    'z-index',
  };

  static const Set<String> _willChangeOnBoxes = {
    'transform',
    'translate',
    'rotate',
    'scale',
    'perspective',
    'contain',
  };

  static const Set<String> _containStacking = {
    'paint',
    'layout',
    'strict',
    'content',
  };

  /// Whether [node] is the containing block of the absolute and fixed boxes
  /// inside it though it need not be positioned, as in Chrome: it has a
  /// filter, or a transform, a perspective or a 3D space it shares, or
  /// `will-change` of one of those, or paint or layout containment, which
  /// `content-visibility: auto` and `hidden` bring; all but the filter only
  /// when it is not an inline box that wraps text.
  bool containsOutOfFlow(int node, ComputedStyle style) {
    final id = _arena.styleId[node];
    final pooled =
        id >= 0 &&
        id < engine.styles.pool.length &&
        identical(engine.styles.pool[id], style);
    if (!pooled) return _applies(node, style, _containsAlone(style));
    if (id >= _contains.length) {
      _contains = Uint8List(id + (id >> 1) + 64)
        ..setRange(0, _contains.length, _contains);
    }
    var known = _contains[id];
    if (known == 0) known = _contains[id] = _containsAlone(style);
    return _applies(node, style, known);
  }

  /// Per style, whether it holds out-of-flow boxes by [containsOutOfFlow]:
  /// 0 not yet known, else [_no], [_yes] or [_ifBox].
  Uint8List _contains = Uint8List(0);

  int _containsAlone(ComputedStyle style) {
    if (_set(style, Prop.filter) || _set(style, Prop.backdropFilter)) {
      return _yes;
    }
    final willChange = _holdsBy(style, Prop.willChange);
    if (willChange == _yes) return _yes;
    if (_transformed(style) || willChange == _ifBox) return _ifBox;
    // `content-visibility: auto` and `hidden` contain the layout of the
    // box, whether its content is shown or skipped.
    switch (style.keywordOf(Prop.contentVisibility)) {
      case Kw.auto || Kw.hidden:
        return _ifBox;
    }
    return _holdsBy(style, Prop.contain);
  }

  int _holdsBy(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return _no;
    final words = _words(atom);
    return switch (prop) {
      Prop.willChange => _by(words, _willChangeFilters, _willChangeHolding),
      _ => _by(words, const {}, _containStacking),
    };
  }

  static const Set<String> _willChangeFilters = {'filter', 'backdrop-filter'};

  static const Set<String> _willChangeHolding = {
    'transform',
    'translate',
    'rotate',
    'scale',
    'perspective',
  };

  /// Whether a property kept as written, such as `transform`, holds
  /// anything but `none`.
  bool _set(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    return atom >= 0 && atom != _none;
  }
}
