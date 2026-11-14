import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/client_rects.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/text/device_units.dart';

/// The client rects of an inline box Chrome culls: one that makes no box of
/// its own on a line, as nothing of a box would show or matter. Chrome
/// lists for it the rects of what it holds, in order: each text node's on
/// each line, each box's it does not cull and, through each it culls, what
/// that holds. A box placed out of the line, a float or an absolutely
/// positioned one, has none, so the text around it gives two rects where
/// the box of an inline that is not culled gives one a line.
abstract final class CulledInline {
  /// The rects of [node], an element shown inline, when Chrome culls it and
  /// it holds something on a line, else `null`.
  static List<ui.Rect>? rectsOf(ClientRects rects, int node) {
    if (!_isCulled(rects, node)) return null;
    final pieces = <ui.Rect>[];
    if (!_collect(rects, node, pieces)) return null;
    if (pieces.isEmpty) return null;
    return pieces;
  }

  /// Adds the rects of what the culled [node] holds to [pieces], its
  /// `::before` box first and its `::after` box last, or returns false where
  /// it holds a block, which splits it as [ClientRects] has it.
  static bool _collect(ClientRects rects, int node, List<ui.Rect> pieces) {
    final arena = rects.engine.arena;
    final (before, after) = _generated(arena, node);
    if (!_collectElement(rects, before, pieces)) return false;
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      final next = arena.flatNextSibling(child);
      if (arena.tagAtom[child] == Atoms.text) {
        pieces.addAll(rects.untransformedText(child));
        // The ellipsis a line clamp ends its line in is a piece of the
        // text it follows.
        if (rects.clampEllipsisOf(child) case final ellipsis?) {
          pieces.add(ellipsis);
        }
      } else if (!_collectElement(rects, child, pieces)) {
        return false;
      }
      child = next;
    }
    return _collectElement(rects, after, pieces);
  }

  /// Adds the rects of [child], held by a culled box, to [pieces]: none when
  /// it is no element or is placed out of the line; false where it is a
  /// block.
  static bool _collectElement(
    ClientRects rects,
    int child,
    List<ui.Rect> pieces,
  ) {
    final engine = rects.engine;
    if (child == DocumentArena.noNode || !engine.arena.isElement(child)) {
      return true;
    }
    final style = engine.style(child);
    final placedOff = style.isOutOfFlow || style.isFloat;
    if (style.display == Kw.none || placedOff) return true;
    if (style.display == Kw.contents) return _collect(rects, child, pieces);
    if (style.display != Kw.inline) return false;
    if (_isCulled(rects, child)) return _collect(rects, child, pieces);
    pieces.addAll(rects.untransformed(child));
    return true;
  }

  /// The `::before` and `::after` boxes of [node], [DocumentArena.noNode]
  /// for one it does not have.
  static (int, int) _generated(DocumentArena arena, int node) {
    if (arena.pseudoNodes.isEmpty) {
      return (DocumentArena.noNode, DocumentArena.noNode);
    }
    return (
      arena.pseudoOf(node, before: true),
      arena.pseudoOf(node, before: false),
    );
  }

  /// Whether Chrome culls the inline box of [node]: it has no padding,
  /// border, margin, background, shadow or outline, is not positioned, and
  /// none of its children, its `::before` and `::after` boxes among them,
  /// is an atomic box, a box with a margin, one moved off the baseline or
  /// one whose text stands in other font metrics. An empty box is never
  /// culled.
  static bool _isCulled(ClientRects rects, int node) {
    final engine = rects.engine;
    final arena = engine.arena;
    if (arena.tagAtom[node] == Atoms.br) return false;
    final (before, after) = _generated(arena, node);
    // The rects of a first letter come with its text's: the box holding it
    // is left whole.
    if (engine.styles.isFirstLetterBox(before)) return false;
    final style = engine.style(node);
    if (style.display != Kw.inline) return false;
    if (engine.measureReplaced(node, style) != null) return false;
    final shows = !_plain(style, engine.units);
    if (shows || style.position != Kw.staticPosition) return false;
    // Text combined upright is one box on its line.
    if (style.keywordOf(Prop.textCombineUpright) != Kw.none) return false;
    final metrics = BoxMetrics(style, 0, engine.units);
    if (_hasMargin(metrics)) return false;
    final box = engine.text.freshBoxes.box(style);
    final ascent = box.ascent;
    final descent = box.descent;
    var holds = false;
    for (final generated in [before, after]) {
      if (generated == DocumentArena.noNode) continue;
      holds = true;
      if (!_keepsCulled(engine, generated, ascent, descent)) return false;
    }
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (!arena.isElement(child)) {
        holds = holds || arena.tagAtom[child] == Atoms.text;
        child = arena.flatNextSibling(child);
        continue;
      }
      holds = true;
      if (!_keepsCulled(engine, child, ascent, descent)) return false;
      child = arena.flatNextSibling(child);
    }
    return holds;
  }

  /// Whether the element [child] leaves the box around it, whose text
  /// stands [ascent] and [descent] about the baseline, culled: it is placed
  /// out of the line or not shown, or an inline on the baseline with no
  /// margin whose text stands in the same metrics.
  static bool _keepsCulled(
    LayoutEngine engine,
    int child,
    double ascent,
    double descent,
  ) {
    final inner = engine.style(child);
    final placedOff = inner.isOutOfFlow || inner.isFloat;
    if (inner.display == Kw.none || placedOff) return true;
    if (inner.display != Kw.inline) return false;
    if (engine.measureReplaced(child, inner) != null) return false;
    if (_hasMargin(BoxMetrics(inner, 0, engine.units))) return false;
    if (inner.keywordOf(Prop.verticalAlign) != Kw.baseline) return false;
    final innerBox = engine.text.freshBoxes.box(inner);
    return innerBox.ascent == ascent && innerBox.descent == descent;
  }

  /// Whether nothing of a box of [style] would show: no padding, border,
  /// background, shadow or outline.
  static bool _plain(ComputedStyle style, DeviceUnits units) {
    final metrics = BoxMetrics(style, 0, units);
    final edges =
        metrics.paddingTop +
        metrics.paddingRight +
        metrics.paddingBottom +
        metrics.paddingLeft +
        metrics.borderTop +
        metrics.borderRight +
        metrics.borderBottom +
        metrics.borderLeft;
    if (edges != 0) return false;
    if (style.backgroundColor >> 24 != 0) return false;
    if (style.rawAtom(Prop.backgroundImage) >= 0) return false;
    if (style.rawAtom(Prop.boxShadow) >= 0) return false;
    final outline = style.keywordOf(Prop.outlineStyle);
    return outline == Kw.none || outline == Kw.hidden;
  }

  static bool _hasMargin(BoxMetrics metrics) =>
      metrics.marginTop != 0 ||
      metrics.marginRight != 0 ||
      metrics.marginBottom != 0 ||
      metrics.marginLeft != 0;
}
