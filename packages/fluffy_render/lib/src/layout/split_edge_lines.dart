import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// The lines Chrome makes for the edges of an inline split around a block
/// when no text shares a line with them: the start edge of an inline whose
/// first block nothing precedes, `<span style="padding-left:4px"><div>`,
/// stands on a line of its own above the block, and the end edge of one
/// whose last block nothing follows on a line below it. A line holding
/// only edges of no width is no line at all.
abstract final class SplitEdgeLines {
  /// The inline ancestors of [block] below [container] that [block] is the
  /// first in flow of ([start]) or the last, innermost first, when their
  /// edges on that side take room; none otherwise.
  static List<int> edgesAt(
    LayoutEngine engine,
    int block,
    int container, {
    required bool start,
  }) {
    final arena = engine.arena;
    final found = <int>[];
    var room = 0.0;
    var child = block;
    var parent = arena.flatParent(block);
    while (parent != container && parent != DocumentArena.noNode) {
      final style = engine.style(parent);
      if (style.display != Kw.inline) return const [];
      if (!_alone(engine, parent, child, start: start)) break;
      found.add(parent);
      room += sideOf(engine, parent, start: start, withMargin: true);
      child = parent;
      parent = arena.flatParent(parent);
    }
    return switch (room > 0) {
      true => found,
      false => const [],
    };
  }

  /// The room the edge of [inline] takes on its [start] side, as its text
  /// reads: border and padding, with its margin when [withMargin] is on.
  static double sideOf(
    LayoutEngine engine,
    int inline, {
    required bool start,
    required bool withMargin,
  }) {
    final style = engine.style(inline);
    final metrics = BoxMetrics(style, 0, engine.units);
    final readsRight = style.keywordOf(Prop.direction) == Kw.rtl;
    final left = start != readsRight;
    final (margin, border, padding) = switch (left) {
      true => (metrics.marginLeft, metrics.borderLeft, metrics.paddingLeft),
      false => (metrics.marginRight, metrics.borderRight, metrics.paddingRight),
    };
    return border +
        padding +
        switch (withMargin) {
          true => margin,
          false => 0,
        };
  }

  /// The height of a line of [container] holding only edges of [inlines],
  /// and where its baseline stands below its top: the strut of
  /// [container] and the inline box of each set on one baseline.
  static ({double height, double baseline}) lineOf(
    LayoutEngine engine,
    int container,
    List<int> inlines,
  ) {
    final boxes = engine.text.freshBoxes;
    final strut = boxes.box(engine.style(container));
    var ascent = strut.ascent;
    var descent = strut.descent;
    for (final inline in inlines) {
      final box = boxes.box(engine.style(inline));
      ascent = math.max(ascent, box.ascent);
      descent = math.max(descent, box.descent);
    }
    return (height: ascent + descent, baseline: ascent);
  }

  /// Whether nothing in flow stands in [parent] before [child] ([start]) or
  /// after it but spaces that collapse away.
  static bool _alone(
    LayoutEngine engine,
    int parent,
    int child, {
    required bool start,
  }) {
    final arena = engine.arena;
    if (arena.pseudoNodes.isNotEmpty &&
        arena.pseudoOf(parent, before: start) != DocumentArena.noNode) {
      return false;
    }
    // Before [child] when [start], after it otherwise.
    var past = false;
    var sibling = arena.flatFirstChild(parent);
    while (sibling != DocumentArena.noNode) {
      if (sibling == child) {
        if (start) return true;
        past = true;
      } else if ((start || past) && !_nothing(engine, sibling)) {
        return false;
      }
      sibling = arena.flatNextSibling(sibling);
    }
    return true;
  }

  static bool _nothing(LayoutEngine engine, int node) {
    final arena = engine.arena;
    if (arena.tagAtom[node] == Atoms.text) {
      return engine.isCollapsibleBlank(node);
    }
    if (!arena.isElement(node)) return true;
    final style = engine.style(node);
    return style.isDisplayNone || style.isOutOfFlow || style.isFloat;
  }
}
