import 'dart:ui';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/engine/annotation_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

Future<int> _pixel(PdfDocument document, Offset at) async {
  final size = await document.pageSize(0);
  final image = await document.render(0, width: size.width.round());
  final data = await image.toByteData();
  final place = (at.dy.floor() * image.width + at.dx.floor()) * 4;
  image.dispose();
  return (data?.getUint32(place) ?? 0) >> 8;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<PdfDocument> open(Uint8List bytes) =>
      PdfDocument.open(PdfSourceRef.bytes(bytes));

  test('marks lines and puts notes on a page', () async {
    // The page is black on its left half.
    final document = await open(onePage('0 0 100 100 re f'));
    final mark = await document.addAnnotation(
      PdfAnnotationKind.highlight,
      page: 0,
      boxes: const [80, 20, 150, 40],
      color: const Color(0xFFFFFF00),
    );
    // Only what is white takes the color.
    expect(await _pixel(document, const Offset(120, 30)), 0xFFFF00);
    expect(await _pixel(document, const Offset(90, 30)), 0x000000);
    await document.addAnnotation(
      PdfAnnotationKind.note,
      page: 0,
      boxes: const [150, 60, 0, 0],
      text: 'Look here',
      author: 'Fox',
    );
    final all = await document.annotations(0);
    expect(
      [for (final one in all) one.kind],
      [
        PdfAnnotationKind.highlight,
        PdfAnnotationKind.note,
      ],
    );
    expect(all.first, mark);
    expect(all.last.boxes, [150, 60, 170, 80]);
    expect(all.last.text, 'Look here');
    expect(all.last.author, 'Fox');
    final age = DateTime.now().difference(all.last.modified ?? DateTime(0));
    expect(age.inMinutes, 0);

    final again = await open(await document.save());
    expect(await again.annotations(0), all);
    final changed = await again.updateAnnotation(
      all.first,
      color: const Color(0xFF00FF00),
      text: 'Green now',
    );
    expect(changed?.text, 'Green now');
    expect(await _pixel(again, const Offset(120, 30)), 0x00FF00);
    await again.removeAnnotation(all.first);
    expect(await _pixel(again, const Offset(120, 30)), 0xFFFFFF);
    expect(await again.annotations(0), [all.last]);
    await again.undo();
    expect(await _pixel(again, const Offset(120, 30)), 0x00FF00);
    await again.removeAnnotations(0);
    expect(await again.annotations(0), isEmpty);
    await document.close();
    await again.close();
  });

  test(
    'draws the other marks where the text is, on turned pages too',
    () async {
      for (final turn in const [0, 90, 180, 270]) {
        for (final kind in const [
          PdfAnnotationKind.underline,
          PdfAnnotationKind.strikeout,
          PdfAnnotationKind.squiggly,
        ]) {
          final document = await open(onePage('', page: '/Rotate $turn'));
          await document.addAnnotation(
            kind,
            page: 0,
            boxes: const [20, 20, 80, 60],
            color: const Color(0xFFFF0000),
          );
          final up = switch (kind) {
            PdfAnnotationKind.strikeout => 0.42,
            _ => 0.06,
          };
          final color = await _pixel(document, Offset(50, 60 - 40 * up));
          expect(color >> 8 & 255, lessThan(200), reason: '$kind at $turn');
          expect(await _pixel(document, const Offset(50, 25)), 0xFFFFFF);
          await document.close();
        }
      }
    },
  );

  test('keeps links and annotations that stand in the page itself', () async {
    final document = await open(
      onePage(
        '',
        page:
            '/Annots [<< /Subtype /Link /Rect [0 0 50 50] '
            '/A << /S /URI /URI (https://example.com) >> >> '
            '<< /Subtype /Stamp /Rect [60 10 90 40] /C [1 0 0] >>]',
      ),
    );
    final other = (await document.annotations(0)).single;
    expect(other.kind, PdfAnnotationKind.other);
    await document.addAnnotation(
      PdfAnnotationKind.note,
      page: 0,
      boxes: const [100, 10, 0, 0],
    );
    await document.removeAnnotation(other);
    final again = await open(await document.save());
    expect((await again.links(0)).single.uri, 'https://example.com');
    expect((await again.annotations(0)).single.kind, PdfAnnotationKind.note);
    await document.close();
    await again.close();
  });

  test('reads and writes times', () {
    final time = DateTime.utc(2024, 2, 29, 23, 5, 9);
    expect(parseDate(formatDate(time)), time);
    expect(
      parseDate("D:20240101013000+02'30'"),
      DateTime.utc(2023, 12, 31, 23),
    );
    expect(parseDate('D:2024'), DateTime.utc(2024));
    expect(parseDate('yesterday'), isNull);
  });
}
