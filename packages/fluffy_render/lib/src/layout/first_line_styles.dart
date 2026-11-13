import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// What a style on a first line becomes, given the element it is the style
/// of, or [DocumentArena.noNode] when none is known.
typedef FirstLineRestyle =
    ComputedStyle Function(ComputedStyle style, int node);

/// The `::first-line` styles the first formatted line of a block is written
/// in: its own, and those of the blocks it starts, whose first formatted
/// line is its first line too.
abstract final class FirstLineStyles {
  /// What each style on the first line of the run of [items] in [block]
  /// becomes, given the element it is the style of inside [block] (or
  /// [DocumentArena.noNode] when none is known), or `null` when the run does
  /// not start the block or no `::first-line` rule reaches it.
  static FirstLineRestyle? of(
    LayoutEngine engine,
    int block,
    List<int> items,
  ) {
    final layers = _layers(engine, block, items);
    if (layers.isEmpty) return null;
    return _restyler(engine, block, layers);
  }

  /// The `::first-line` styles of the first line of the run of [items] in
  /// [block], the outermost block's first, whose boxes stand around the
  /// line; none when the run does not start the block.
  static List<ComputedStyle> lineStylesOf(
    LayoutEngine engine,
    int block,
    List<int> items,
  ) => [
    for (final (_, line) in _layers(engine, block, items).reversed) line,
  ];

  /// The blocks whose first line the run of [items] in [block] starts, each
  /// with its `::first-line` style, innermost first.
  static List<(ComputedStyle, ComputedStyle)> _layers(
    LayoutEngine engine,
    int block,
    List<int> items,
  ) {
    final styles = engine.styles;
    if (!styles.hasFirstLines || items.isEmpty) return const [];
    final arena = engine.arena;
    if (!_anyAround(engine, block)) return const [];
    if (!_startsBlock(engine, block, items.first)) return const [];
    final layers = <(ComputedStyle, ComputedStyle)>[];
    var holder = block;
    while (holder != DocumentArena.noNode && arena.isElement(holder)) {
      if (styles.firstLineOf(holder) case final line?) {
        layers.add((engine.style(holder), line));
      }
      final parent = arena.flatParent(holder);
      if (parent == DocumentArena.noNode || !arena.isElement(parent)) break;
      final passesUp =
          _isBlockFlow(engine.style(holder)) &&
          _isBlockFlow(engine.style(parent)) &&
          _startsBlock(engine, parent, holder);
      if (!passesUp) break;
      holder = parent;
    }
    return layers;
  }

  /// The first-line boxes stand inside [block], the innermost block, around
  /// its text: what the blocks around it set of their own gives way to the
  /// line's as what [block] does, so each layer is measured against
  /// [block]'s style, the innermost first, whose properties an outer line
  /// then leaves as they are.
  static FirstLineRestyle _restyler(
    LayoutEngine engine,
    int block,
    List<(ComputedStyle, ComputedStyle)> innermostFirst,
  ) {
    final styles = engine.styles;
    final arena = engine.arena;
    final base = engine.style(block);
    final known = Map<ComputedStyle, ComputedStyle>.identity();
    final byNode = <int, ComputedStyle>{};
    return (style, node) {
      if (node < 0 || node == block || !arena.isElement(node)) {
        return known[style] ??= _restyled(styles, style, base, innermostFirst);
      }
      if (byNode[node] case final restyled?) return restyled;
      final own = _ownBetween(engine, node, block);
      return byNode[node] = _restyled(
        styles,
        style,
        base,
        innermostFirst,
        own: own,
        relativeSizes: true,
      );
    };
  }

  /// The first-line properties an element from [node] up to [block],
  /// [block] left out, sets to a value of its own, which its text keeps on
  /// the first line: a span set to the block's own font size stays at it,
  /// where one that inherits it takes the first line's.
  static Set<int> _ownBetween(LayoutEngine engine, int node, int block) {
    final arena = engine.arena;
    final own = <int>{};
    var cursor = node;
    while (cursor != DocumentArena.noNode &&
        cursor != block &&
        arena.isElement(cursor)) {
      own.addAll(engine.styles.ownFirstLineProps(cursor));
      cursor = arena.flatParent(cursor);
    }
    return own;
  }

  /// Whether [block] or a block around it in the same block flow has a
  /// `::first-line` style: a page with such rules matches few blocks, and
  /// asking whether a run starts its blocks goes over their children.
  static bool _anyAround(LayoutEngine engine, int block) {
    final arena = engine.arena;
    final styles = engine.styles;
    var holder = block;
    while (holder != DocumentArena.noNode && arena.isElement(holder)) {
      if (styles.firstLineOf(holder) != null) return true;
      if (!_isBlockFlow(engine.style(holder))) return false;
      holder = arena.flatParent(holder);
    }
    return false;
  }

  static ComputedStyle _restyled(
    StyleEngine styles,
    ComputedStyle style,
    ComputedStyle block,
    List<(ComputedStyle, ComputedStyle)> layers, {
    Set<int> own = const {},
    bool relativeSizes = false,
  }) {
    var out = style;
    for (final (holder, line) in layers) {
      out = styles.onFirstLine(
        out,
        block,
        line,
        own: own,
        relativeSizes: relativeSizes,
        around: holder,
      );
    }
    return out;
  }

  /// Whether [first] is the first thing in [block] that makes a line or a
  /// box in its flow: only collapsible space, and boxes out of the flow or
  /// not shown, come before it.
  static bool _startsBlock(LayoutEngine engine, int block, int first) {
    final arena = engine.arena;
    for (final child in engine.flowChildren(block)) {
      if (child == first) return true;
      if (arena.isElement(child)) {
        final style = engine.style(child);
        final skipped =
            style.isDisplayNone || style.isOutOfFlow || style.isFloat;
        if (!skipped) return false;
        continue;
      }
      if (arena.tagAtom[child] != Atoms.text) continue;
      if (arena.textOf(child).trim().isNotEmpty) return false;
    }
    return false;
  }

  /// Whether a box in [style] lays its content out in block flow, through
  /// which a first formatted line reaches.
  static bool _isBlockFlow(ComputedStyle style) => switch (style.display) {
    Kw.block || Kw.listItem => true,
    _ => false,
  };
}
