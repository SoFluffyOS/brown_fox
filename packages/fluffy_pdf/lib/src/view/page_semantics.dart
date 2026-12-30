import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/text/page_lines.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/rendering.dart';

/// Tells screen readers the lines of the pages in view, the links and the
/// fields. Paints nothing.
final class PageSemantics extends CustomPainter {
  const PageSemantics({
    required this.viewport,
    required this.textOf,
    required this.linksOf,
    required this.onLink,
    required this.fieldsOf,
    required this.onField,
  });

  final PdfViewport viewport;

  /// Null while the text or the links of a page are being read.
  final PageText? Function(int page) textOf;
  final List<PageLink>? Function(int page) linksOf;
  final void Function(PageLink link) onLink;
  final List<PdfFormField> Function(int page) fieldsOf;

  /// Called to fill in what is at a box.
  final void Function(PdfFieldBox box) onField;

  /// Touches are for the pages below.
  @override
  bool hitTest(Offset position) => false;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(PageSemantics oldDelegate) => false;

  @override
  bool shouldRebuildSemantics(PageSemantics oldDelegate) => true;

  @override
  SemanticsBuilderCallback get semanticsBuilder => _build;

  List<CustomPainterSemantics> _build(Size size) {
    final view = Offset.zero & size;
    final nodes = <CustomPainterSemantics>[];
    final (from, to) = viewport.visiblePages;
    for (var page = from; page <= to; page++) {
      final text = textOf(page);
      final links = linksOf(page) ?? const [];
      if (text != null) _addLines(nodes, view, page, text);
      for (final link in links) {
        final rect = _place(page, [
          link.left,
          link.top,
          link.right,
          link.bottom,
        ]);
        if (!rect.overlaps(view)) continue;
        nodes.add(
          CustomPainterSemantics(
            rect: rect,
            properties: SemanticsProperties(
              link: true,
              label: _textIn(text, link),
              textDirection: TextDirection.ltr,
              onTap: () => onLink(link),
            ),
          ),
        );
      }
      for (final field in fieldsOf(page)) {
        for (final box in field.boxes) {
          final rect = _place(page, [
            box.left,
            box.top,
            box.right,
            box.bottom,
          ]);
          if (!rect.overlaps(view)) continue;
          nodes.add(_field(rect, field, box));
        }
      }
    }
    return nodes;
  }

  CustomPainterSemantics _field(
    Rect rect,
    PdfFormField field,
    PdfFieldBox box,
  ) {
    final isSwitch =
        field.kind == PdfFieldKind.checkBox || field.kind == PdfFieldKind.radio;
    final name = switch (field.label) {
      '' => field.name,
      final label => label,
    };
    return CustomPainterSemantics(
      rect: rect,
      properties: SemanticsProperties(
        label: name,
        textDirection: _directionOf(name),
        value: switch (isSwitch || field.isPassword) {
          true => null,
          false => field.values.join(', '),
        },
        checked: switch (isSwitch) {
          true => field.values.contains(box.choice),
          false => null,
        },
        inMutuallyExclusiveGroup: field.kind == PdfFieldKind.radio,
        textField: field.kind == PdfFieldKind.text,
        readOnly: field.kind == PdfFieldKind.text && field.isReadOnly,
        button:
            field.kind == PdfFieldKind.button ||
            field.kind == PdfFieldKind.comboBox,
        onTap: switch (field.isReadOnly) {
          true => null,
          false => () => onField(box),
        },
      ),
    );
  }

  void _addLines(
    List<CustomPainterSemantics> nodes,
    Rect view,
    int page,
    PageText text,
  ) {
    var start = 0;
    for (final line in text.text.split('\n')) {
      final end = start + line.length;
      final boxes = text.boxesOf(start, end);
      start = end + 1;
      if (boxes.isEmpty || line.trim().isEmpty) continue;
      final rect = _place(page, boxes);
      if (!rect.overlaps(view)) continue;
      nodes.add(
        CustomPainterSemantics(
          rect: rect,
          properties: SemanticsProperties(
            label: line,
            textDirection: _directionOf(line),
          ),
        ),
      );
    }
  }

  static final RegExp _rightToLeft = RegExp(r'[\u0590-\u08FF\uFB1D-\uFEFC]');

  static TextDirection _directionOf(String line) =>
      switch (_rightToLeft.hasMatch(line)) {
        true => TextDirection.rtl,
        false => TextDirection.ltr,
      };

  Rect _place(int page, List<double> box) => Rect.fromPoints(
    viewport.positionOf(page, Offset(box[0], box[1])),
    viewport.positionOf(page, Offset(box[2], box[3])),
  );

  /// What the link says, or where it leads if it is a picture.
  static String _textIn(PageText? text, PageLink link) {
    final label = StringBuffer();
    if (text != null) {
      final boxes = text.boxes;
      for (var i = 0; i < text.text.length; i++) {
        final x = (boxes[i * 4] + boxes[i * 4 + 2]) / 2;
        final y = (boxes[i * 4 + 1] + boxes[i * 4 + 3]) / 2;
        final isInside =
            x >= link.left &&
            x <= link.right &&
            y >= link.top &&
            y <= link.bottom;
        if (isInside) label.write(text.text[i]);
      }
    }
    if (label.isNotEmpty) return label.toString().trim();
    return link.uri ?? '${link.page + 1}';
  }
}
