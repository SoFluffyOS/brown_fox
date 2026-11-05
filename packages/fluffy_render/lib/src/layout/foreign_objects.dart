import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_svg/fluffy_svg.dart';

/// The HTML content of the `<foreignObject>` elements of inline `<svg>`
/// elements, laid out as Chrome lays it out: a block of the size the
/// element's `width` and `height` give in its user space, whatever the
/// transforms above it, which only move and scale what it draws.
///
/// Each one is laid out at the origin of the box chain it hangs in, so its
/// content's positions are relative to its corner; painting and client
/// rects carry them into the SVG's user space.
final class ForeignObjects {
  ForeignObjects(this.engine);

  final LayoutEngine engine;

  DocumentArena get _arena => engine.arena;

  late final SvgRenderer _svg = SvgRenderer(
    arena: _arena,
    styles: engine.styles,
  );

  late final int _svgAtom = _arena.atoms.intern('svg');

  /// Lays out every `<foreignObject>` of a shown inline `<svg>`.
  void layoutAll() {
    final atom = _arena.atoms.lookup('foreignobject');
    if (atom < 0) return;
    for (var node = 0; node < _arena.length; node++) {
      if (_arena.tagAtom[node] != atom || !_arena.isConnected(node)) continue;
      final svg = outerSvg(node);
      if (svg == DocumentArena.noNode) continue;
      final box = boxOf(node, svg);
      if (box == null) continue;
      engine.block.layout(
        node,
        box.width,
        forcedWidth: box.width,
        forcedHeight: box.height,
        containingHeight: box.height,
        bfcRoot: true,
      );
      engine.setPosition(node, 0, 0);
    }
  }

  /// The outermost `<svg>` above [node], laid out as a box of the page, or
  /// [DocumentArena.noNode].
  int outerSvg(int node) {
    var found = DocumentArena.noNode;
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (_arena.tagAtom[cursor] == _svgAtom) found = cursor;
      cursor = _arena.flatParent(cursor);
    }
    return found;
  }

  /// The `<foreignObject>` [node] is in, or [DocumentArena.noNode].
  int foreignObjectOf(int node) {
    final atom = _arena.atoms.lookup('foreignobject');
    if (atom < 0) return DocumentArena.noNode;
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (_arena.tagAtom[cursor] == atom) return cursor;
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// The content box of the laid out [svg], in document coordinates.
  ui.Rect contentOf(int svg) {
    final box = engine.borderBoxInDocument(svg);
    final metrics = BoxMetrics(engine.style(svg), box.width, engine.units);
    return ui.Rect.fromLTRB(
      box.left + metrics.contentLeft,
      box.top + metrics.contentTop,
      box.right - metrics.borderRight - metrics.paddingRight,
      box.bottom - metrics.borderBottom - metrics.paddingBottom,
    );
  }

  /// The box of the `<foreignObject>` [node] in its user space, `null` when
  /// it is not shown or empty.
  ui.Rect? boxOf(int node, int svg) {
    if (engine.deferral.isDeferred(svg)) return null;
    if (engine.style(svg).isDisplayNone) return null;
    final content = contentOf(svg);
    final placed = _svg.placeOf(svg, content, node);
    return placed?.$2;
  }

  /// The matrix from the user space of the `<foreignObject>` [node] to the
  /// document, and its box there; `null` when it is not shown.
  (Affine, ui.Rect)? placeOf(int node, int svg) {
    final placed = _svg.placeOf(svg, contentOf(svg), node);
    if (placed == null) return null;
    final (matrix, box) = placed;
    if (box == null) return null;
    return (matrix, box);
  }
}
