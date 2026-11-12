import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';

/// How far in document order a restyle must go before a geometry read of
/// one box, so the read sees every style that places or sizes it.
abstract final class StyleReach {
  /// The element whose subtree ends the restyle a read of [target] needs,
  /// with the styles of [target] and its ancestors up to date: the
  /// outermost box above [target] laid out together with what follows
  /// [target] in it, or [target] itself when it sits in block flow all
  /// the way up, where what comes after a box cannot move or size it.
  /// Past an absolute box it is the box it is placed against, past a
  /// sticky one its parent or the scroller its content sizes.
  static int of(DocumentArena arena, StyleEngine styles, int target) {
    var reach = target;
    var cursor = target;
    while (arena.isElement(cursor)) {
      final own = styles.styleOf(cursor);
      final parent = arena.flatParent(cursor);
      final hasParent =
          parent != DocumentArena.noNode && arena.isElement(parent);
      switch (own.position) {
        case Kw.absolute || Kw.fixed:
          final block = _containingBlock(arena, styles, cursor, own);
          if (block != DocumentArena.noNode) {
            // The box is placed against the padding box of [block], which
            // all of its content sizes.
            reach = block;
            cursor = block;
            continue;
          }
          // Against the viewport: the flow before it gives a static
          // position, and the insets of an axis set give the rest.
          if (!_needsStaticPosition(own) || !hasParent) return reach;
          cursor = parent;
          continue;
        case Kw.sticky:
          // Held inside its parent's box and its scroller's view.
          final scroller = _scroller(arena, styles, cursor);
          if (scroller == DocumentArena.noNode && !hasParent) return reach;
          reach = switch (scroller) {
            DocumentArena.noNode => parent,
            _ => scroller,
          };
          cursor = reach;
          continue;
      }
      if (!hasParent) break;
      if (!placesAlone(own, styles.styleOf(parent))) reach = parent;
      cursor = parent;
    }
    return reach;
  }

  /// Whether a box of style [own] inside a parent of style [parent] is
  /// placed and sized by what comes before it, by its own content and by
  /// the parent's width alone, as a block in the block flow of a block
  /// whose width does not follow its content is. A box in a line, a flex
  /// or grid item, a table part, a box in columns and the child of a box
  /// sized to its content are laid out with what follows them.
  static bool placesAlone(ComputedStyle own, ComputedStyle parent) {
    final isBlock = switch (own.display) {
      Kw.block || Kw.listItem || Kw.flowRoot || Kw.table => true,
      Kw.flex || Kw.grid => true,
      _ => false,
    };
    final parentStacksBlocks = switch (parent.display) {
      Kw.block || Kw.listItem || Kw.flowRoot => true,
      _ => false,
    };
    return isBlock &&
        parentStacksBlocks &&
        !_sizedByContent(parent) &&
        !own.writesVertically &&
        !parent.writesVertically &&
        !_inColumns(parent);
  }

  /// The positioned ancestor an absolute box is placed against, as layout
  /// finds it, or [DocumentArena.noNode] for the viewport, which a fixed
  /// box always is placed against.
  static int _containingBlock(
    DocumentArena arena,
    StyleEngine styles,
    int node,
    ComputedStyle style,
  ) {
    final fixed = style.position == Kw.fixed;
    var cursor = arena.flatParent(node);
    while (cursor > 0 && arena.isElement(cursor)) {
      final isRoot = arena.flatParent(cursor) <= 0;
      if (isRoot) return DocumentArena.noNode;
      final holder = styles.styleOf(cursor);
      // A transformed box holds fixed boxes too.
      if (holder.containsByTransform) return cursor;
      if (!fixed && holder.position != Kw.staticPosition) return cursor;
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// The nearest box above [node] that scrolls its content and is sized by
  /// it, which a sticky box is held in view of; [DocumentArena.noNode] for
  /// the viewport or a scroller of a set height.
  static int _scroller(DocumentArena arena, StyleEngine styles, int node) {
    var cursor = arena.flatParent(node);
    while (cursor > 0 && arena.isElement(cursor)) {
      final style = styles.styleOf(cursor);
      if (style.isScrollContainer) {
        final isRoot = arena.flatParent(cursor) <= 0;
        final sized = !style.isAuto(Prop.height);
        if (isRoot || sized) return DocumentArena.noNode;
        return cursor;
      }
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// Whether an out-of-flow box takes part of its place from where the
  /// flow would have put it: both insets of an axis are `auto`.
  static bool _needsStaticPosition(ComputedStyle style) =>
      (style.isAuto(Prop.top) && style.isAuto(Prop.bottom)) ||
      (style.isAuto(Prop.left) && style.isAuto(Prop.right));

  static bool _sizedByContent(ComputedStyle style) {
    if (style.isFloat || style.isOutOfFlow) return true;
    if (style.kindOf(Prop.width) != ValueKind.keyword) return false;
    return switch (style.keywordOf(Prop.width)) {
      Kw.minContent || Kw.maxContent || Kw.fitContent => true,
      _ => false,
    };
  }

  static bool _inColumns(ComputedStyle style) =>
      !style.isAuto(Prop.columnCount) || !style.isAuto(Prop.columnWidth);
}
