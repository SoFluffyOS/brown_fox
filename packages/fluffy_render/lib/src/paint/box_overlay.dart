import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// An element's boxes as [BoxModelOverlay.measure] found them, in document
/// coordinates, and the name its label shows.
typedef BoxModelBoxes = ({
  ui.Rect margin,
  ui.Rect border,
  ui.Rect padding,
  ui.Rect content,
  String name,
});

/// Draws an element's box model over the page: margin, border, padding and
/// content in separate tints, with a label naming the element and its size.
final class BoxModelOverlay {
  BoxModelOverlay({
    this.contentColor = const ui.Color(0x663B82F6),
    this.paddingColor = const ui.Color(0x6672B05D),
    this.borderColor = const ui.Color(0x66E6C65C),
    this.marginColor = const ui.Color(0x80E06634),
  });

  final ui.Color contentColor;
  final ui.Color paddingColor;
  final ui.Color borderColor;
  final ui.Color marginColor;

  final ui.Paint _paint = ui.Paint();

  /// Paints [node] over the document, in document coordinates.
  void paint(
    ui.Canvas canvas,
    FluffyDocument document,
    int node,
    ui.Rect visible,
  ) {
    final boxes = measure(document, node);
    if (boxes == null) return;
    paintBoxes(canvas, boxes, visible);
  }

  /// The boxes of [node] in document coordinates and the label naming it,
  /// or `null` when it is no element or is not rendered: what [paintBoxes]
  /// draws once the document is gone.
  BoxModelBoxes? measure(FluffyDocument document, int node) {
    final engine = document.layout;
    if (node < 0 || node >= document.arena.length) return null;
    if (!document.arena.isElement(node)) return null;
    final style = engine.style(node);
    if (style.isDisplayNone) return null;
    final border = engine.borderBoxInDocument(node);
    final parent = document.arena.flatParent(node);
    final basis = switch (parent == DocumentArena.noNode) {
      true => engine.width(node),
      false => engine.width(parent),
    };
    final metrics = BoxMetrics(style, basis, engine.units);
    final margin = ui.Rect.fromLTRB(
      border.left - metrics.marginLeft,
      border.top - metrics.marginTop,
      border.right + metrics.marginRight,
      border.bottom + metrics.marginBottom,
    );
    final padding = ui.Rect.fromLTRB(
      border.left + metrics.borderLeft,
      border.top + metrics.borderTop,
      border.right - metrics.borderRight,
      border.bottom - metrics.borderBottom,
    );
    final content = ui.Rect.fromLTRB(
      padding.left + metrics.paddingLeft,
      padding.top + metrics.paddingTop,
      padding.right - metrics.paddingRight,
      padding.bottom - metrics.paddingBottom,
    );
    return (
      margin: margin,
      border: border,
      padding: padding,
      content: content,
      name: _nameOf(document, node),
    );
  }

  /// Paints [boxes] as [measure] found them, in document coordinates, with
  /// the label kept inside [visible].
  void paintBoxes(ui.Canvas canvas, BoxModelBoxes boxes, ui.Rect visible) {
    _ring(canvas, boxes.margin, boxes.border, marginColor);
    _ring(canvas, boxes.border, boxes.padding, borderColor);
    _ring(canvas, boxes.padding, boxes.content, paddingColor);
    _paint.color = contentColor;
    canvas.drawRect(boxes.content, _paint);
    _label(canvas, boxes.name, boxes.border, visible);
  }

  void _ring(ui.Canvas canvas, ui.Rect outer, ui.Rect inner, ui.Color color) {
    if (outer == inner) return;
    _paint.color = color;
    final path = ui.Path()
      ..fillType = ui.PathFillType.evenOdd
      ..addRect(outer)
      ..addRect(inner);
    canvas.drawPath(path, _paint);
  }

  String _nameOf(FluffyDocument document, int node) {
    final arena = document.arena;
    final tag = arena.atoms.resolve(arena.tagAtom[node]);
    final id = arena.attribute(node, Atoms.idAttr);
    final cls = arena.attribute(node, Atoms.classAttr);
    final name = StringBuffer(tag);
    if (id != null) name.write('#$id');
    if (cls != null && cls.trim().isNotEmpty) {
      name.write('.${cls.trim().split(RegExp(r'\s+')).join('.')}');
    }
    return name.toString();
  }

  void _label(
    ui.Canvas canvas,
    String name,
    ui.Rect border,
    ui.Rect visible,
  ) {
    final size = '${border.width.round()} × ${border.height.round()}';
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontSize: 11,
              textDirection: ui.TextDirection.ltr,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: const ui.Color(0xFFFFFFFF),
              fontSize: 11,
              fontWeight: ui.FontWeight.w600,
            ),
          )
          ..addText('$name  ')
          ..pushStyle(
            ui.TextStyle(color: const ui.Color(0xFFE0E0E0), fontSize: 11),
          )
          ..addText(size);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 400));
    final width = paragraph.longestLine + 12;
    final height = paragraph.height + 6;
    var top = border.top - height - 4;
    if (top < visible.top) top = border.bottom + 4;
    final left = border.left.clamp(
      visible.left,
      (visible.right - width).clamp(visible.left, double.infinity),
    );
    _paint.color = const ui.Color(0xE6202020);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(left, top, width, height),
        const ui.Radius.circular(4),
      ),
      _paint,
    );
    canvas.drawParagraph(paragraph, ui.Offset(left + 6, top + 3));
    paragraph.dispose();
  }
}
