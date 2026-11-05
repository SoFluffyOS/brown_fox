import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/client_rects.dart';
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

  /// Adds the rects of what the culled [node] holds to [pieces], or returns
  /// false where it holds a block, which splits it as [ClientRects] has it.
  static bool _collect(ClientRects rects, int node, List<ui.Rect> pieces) {
    final engine = rects.engine;
    final arena = engine.arena;
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      final next = arena.flatNextSibling(child);
      if (arena.tagAtom[child] == Atoms.text) {
        pieces.addAll(rects.untransformedText(child));
        child = next;
        continue;
      }
      if (!arena.isElement(child)) {
        child = next;
        continue;
      }
      final style = engine.style(child);
      final placedOff = style.isOutOfFlow || style.isFloat;
      if (style.display == Kw.none || placedOff) {
        child = next;
        continue;
      }
      if (style.display == Kw.contents) {
        if (!_collect(rects, child, pieces)) return false;
        child = next;
        continue;
      }
      if (style.display != Kw.inline) return false;
      final culled = _isCulled(rects, child);
      if (culled && !_collect(rects, child, pieces)) return false;
      if (!culled) pieces.addAll(rects.untransformed(child));
      child = next;
    }
    return true;
  }

  /// Whether Chrome culls the inline box of [node]: it has no padding,
  /// border, margin, background, shadow or outline, is not positioned, and
  /// none of its children is an atomic box, a box with a margin, one moved
  /// off the baseline or one whose text stands in other font metrics. An
  /// empty box is never culled.
  static bool _isCulled(ClientRects rects, int node) {
    final engine = rects.engine;
    final arena = engine.arena;
    if (arena.tagAtom[node] == Atoms.br) return false;
    // What a ::before or ::after box holds is left to the rects of the box.
    final generated =
        arena.pseudoNodes.isNotEmpty &&
        (arena.pseudoOf(node, before: true) != DocumentArena.noNode ||
            arena.pseudoOf(node, before: false) != DocumentArena.noNode);
    if (generated) return false;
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
    var holds = false;
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (!arena.isElement(child)) {
        holds = holds || arena.tagAtom[child] == Atoms.text;
        child = arena.flatNextSibling(child);
        continue;
      }
      holds = true;
      final inner = engine.style(child);
      final placedOff = inner.isOutOfFlow || inner.isFloat;
      if (inner.display == Kw.none || placedOff) {
        child = arena.flatNextSibling(child);
        continue;
      }
      if (inner.display != Kw.inline) return false;
      if (engine.measureReplaced(child, inner) != null) return false;
      if (_hasMargin(BoxMetrics(inner, 0, engine.units))) return false;
      if (inner.keywordOf(Prop.verticalAlign) != Kw.baseline) return false;
      final innerBox = engine.text.freshBoxes.box(inner);
      final sameMetrics =
          innerBox.ascent == box.ascent && innerBox.descent == box.descent;
      if (!sameMetrics) return false;
      child = arena.flatNextSibling(child);
    }
    return holds;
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
