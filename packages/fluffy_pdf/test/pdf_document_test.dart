import 'dart:ui' as ui;

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

const _font =
    '/Font << /F << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >>';

Future<List<int>> _pixel(ui.Image image, int x, int y) async {
  final data = await image.toByteData();
  final at = (y * image.width + x) * 4;
  return data?.buffer.asUint8List(at, 3) ?? const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads the text of a page, with the gaps between words', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        onePage(
          'BT /F 12 Tf 10 50 Td [(Hello) -600 (world)] TJ 0 -20 Td (Next) Tj ET',
          resources: _font,
        ),
      ),
    );
    addTearDown(document.close);
    expect(document.pageCount, 1);
    expect(await document.pageSize(0), const ui.Size(200, 100));
    final text = await document.text(0);
    expect(text.text, 'Hello world\nNext');
    expect(text.boxes.length, text.text.length * 4);
  });

  test('draws a page into an image', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(onePage('0 0 1 rg 0 0 100 100 re f')),
    );
    addTearDown(document.close);
    final image = await document.render(0, width: 400);
    addTearDown(image.dispose);
    expect((image.width, image.height), (400, 200));
    expect(await _pixel(image, 50, 100), [0, 0, 255]);
    expect(await _pixel(image, 300, 100), [255, 255, 255]);
  });

  test('draws the words after a space', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        onePage(
          'BT /F 40 Tf 10 30 Td (I I I I) Tj ET',
          resources: _font,
        ),
      ),
    );
    addTearDown(document.close);
    final image = await document.render(0, width: 200);
    addTearDown(image.dispose);
    final data = await image.toByteData();
    var letters = 0;
    var wasDark = false;
    for (var x = 0; x < 200; x++) {
      final isDark = (data?.getUint8((55 * 200 + x) * 4) ?? 255) < 128;
      if (isDark && !wasDark) letters++;
      wasDark = isDark;
    }
    expect(letters, 4);
  });

  test('finds links and the table of contents', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        buildPdf([
          '<< /Type /Catalog /Pages 2 0 R /Outlines 5 0 R >>',
          '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 '
              '/MediaBox [0 0 200 100] >>',
          '<< /Type /Page /Parent 2 0 R /Annots ['
              '<< /Subtype /Link /Rect [10 10 50 30] '
              '/A << /S /URI /URI (https://example.com) >> >> '
              '<< /Subtype /Link /Rect [60 10 90 30] '
              '/Dest [4 0 R /XYZ 0 80 0] >>] >>',
          '<< /Type /Page /Parent 2 0 R >>',
          '<< /First 6 0 R /Last 6 0 R >>',
          '<< /Title (Chapter) /Parent 5 0 R /Dest [4 0 R /Fit] >>',
        ]),
      ),
    );
    addTearDown(document.close);
    final links = await document.links(0);
    expect(links.first.uri, 'https://example.com');
    expect(
      (links.first.left, links.first.top, links.first.bottom),
      (10, 70, 90),
    );
    expect((links.last.page, links.last.y), (1, 20));
    final outline = await document.outline();
    expect((outline.single.title, outline.single.page), ('Chapter', 1));
  });

  test('says what is wrong with a file', () async {
    await expectLater(
      PdfDocument.open(PdfSourceRef.bytes(onePage('').sublist(0, 12))),
      throwsA(
        isA<PdfException>().having((e) => e.error, 'error', PdfError.invalid),
      ),
    );
    await expectLater(
      PdfDocument.open(const PdfSourceRef.file('/nowhere.pdf')),
      throwsA(
        isA<PdfException>().having((e) => e.error, 'error', PdfError.file),
      ),
    );
  });

  testWidgets('shows a document, jumps and zooms', (tester) async {
    final pages = [for (var i = 0; i < 30; i++) '${i + 3} 0 R'].join(' ');
    final bytes = buildPdf([
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [$pages] /Count 30 /MediaBox [0 0 200 100] >>',
      for (var i = 0; i < 30; i++) '<< /Type /Page /Parent 2 0 R >>',
    ]);
    final controller = PdfViewController();
    final seen = <int>[];
    await tester.runAsync(() async {
      await tester.pumpWidget(
        PdfView(
          PdfSourceRef.bytes(bytes),
          controller: controller,
          onPageChanged: seen.add,
        ),
      );
      for (var i = 0; i < 100 && !controller.isReady; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(controller.pageCount, 30);
    controller.jumpToPage(20);
    await tester.pump();
    expect(controller.page, greaterThanOrEqualTo(20));
    expect(seen, isNotEmpty);
    controller.setZoom(3);
    expect(controller.zoom, 3);
    controller.setZoom(100);
    expect(controller.zoom, 8);
    await tester.pumpWidget(const SizedBox());
    expect(controller.isReady, isFalse);
  });

  testWidgets('shows the error when a document cannot be opened', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PdfView(
            const PdfSourceRef.file('/nowhere.pdf'),
            errorBuilder: (_, error) => Text('$error'),
          ),
        ),
      );
      for (var i = 0; i < 100 && find.byType(Text).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(find.byType(Text), findsOneWidget);
  });
}
