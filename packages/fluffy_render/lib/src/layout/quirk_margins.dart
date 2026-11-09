import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/margin_escape.dart';

/// In quirks mode the margin a browser gives a paragraph, heading or list by
/// default does not apply above the first or below the last block in a body
/// or table cell, nor where it would collapse through the blocks around it
/// into that edge.
abstract final class QuirkMargins {
  /// Zeroes the margins of [metrics] that quirks mode drops from [node].
  static void apply(
    LayoutEngine engine,
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
  ) {
    if (!engine.styles.quirksMode) return;
    final tag = engine.arena.tagAtom[node];
    final defaultEms = _defaultEms(tag, engine.arena.atoms.resolve(tag));
    if (defaultEms == 0) return;
    final fromUserAgent = defaultEms * style.fontSize;
    final dropsTop =
        metrics.marginTop > 0 &&
        (metrics.marginTop - fromUserAgent).abs() < _layoutUnit &&
        _reachesContainerEdge(engine, node, top: true);
    if (dropsTop) metrics.marginTop = 0;
    final dropsBottom =
        _quirkyBottom(tag, engine.arena.atoms.resolve(tag)) &&
        metrics.marginBottom > 0 &&
        (metrics.marginBottom - fromUserAgent).abs() < _layoutUnit &&
        _reachesContainerEdge(engine, node, top: false);
    if (dropsBottom) metrics.marginBottom = 0;
  }

  /// How far a margin snapped to layout units may be from the one the
  /// browser's style gives and still be it: 0.83em of 24px is 19.92, laid
  /// out as 19.90625.
  static const double _layoutUnit = 1 / 64 + 0.001;

  /// Whether the margin of [node] on the [top] or bottom side collapses into
  /// that edge of a body or table cell: [node] is its first (or last) block,
  /// or that of blocks in it whose margins collapse through the same edge.
  static bool _reachesContainerEdge(
    LayoutEngine engine,
    int node, {
    required bool top,
  }) {
    final arena = engine.arena;
    var cursor = node;
    while (true) {
      final parent = arena.flatParent(cursor);
      if (parent == DocumentArena.noNode || !arena.isElement(parent)) {
        return false;
      }
      final edgeChild = switch (top) {
        true => firstBlockChild(engine, parent, skipEmpty: true),
        false => lastBlockChild(engine, parent, skipEmpty: true),
      };
      if (edgeChild != cursor) return false;
      final parentTag = arena.tagAtom[parent];
      final isContainer =
          parentTag == Atoms.body ||
          parentTag == Atoms.td ||
          parentTag == Atoms.th;
      if (isContainer) return true;
      if (!_passesMargin(engine, parent, top: top)) return false;
      cursor = parent;
    }
  }

  /// Whether a child's margin on the [top] or bottom side collapses through
  /// that edge of [node].
  static bool _passesMargin(
    LayoutEngine engine,
    int node, {
    required bool top,
  }) {
    final style = engine.style(node);
    final display = style.display;
    final isFlow = display == Kw.block || display == Kw.listItem;
    if (!isFlow ||
        style.isScrollContainer ||
        style.isFloat ||
        style.isOutOfFlow) {
      return false;
    }
    final box = BoxMetrics(style, engine.viewportWidth, engine.units);
    if (top) return box.borderTop + box.paddingTop == 0;
    final minHeightSet =
        style.kindOf(Prop.minHeight) == ValueKind.length &&
        (style.pxOf(Prop.minHeight) != 0 ||
            style.percentOf(Prop.minHeight) != 0);
    return box.borderBottom + box.paddingBottom == 0 &&
        style.isAuto(Prop.height) &&
        !minHeightSet;
  }

  /// The vertical margin the browser's own style gives a [tag] ([name]), in
  /// ems; the quirk drops it above the first block, and below the last only
  /// where [_quirkyBottom] holds.
  static double _defaultEms(int tag, String name) => switch (tag) {
    Atoms.p ||
    Atoms.ul ||
    Atoms.ol ||
    Atoms.dl ||
    Atoms.blockquote ||
    Atoms.pre ||
    Atoms.menu ||
    Atoms.h3 => 1,
    Atoms.h1 => 0.67,
    Atoms.h2 => 0.83,
    Atoms.h4 => 1.33,
    Atoms.h5 => 1.67,
    Atoms.h6 => 2.33,
    _ => switch (name) {
      'dir' || 'xmp' || 'listing' => 1,
      _ => 0,
    },
  };

  /// Whether the browser's own bottom margin of a [tag] ([name]) is quirky
  /// too: a paragraph's and preformatted text's are, a list's, a quote's and
  /// a heading's are not.
  static bool _quirkyBottom(int tag, String name) => switch (tag) {
    Atoms.p || Atoms.pre => true,
    _ => name == 'xmp' || name == 'listing',
  };
}
