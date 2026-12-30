import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

/// Four pages of 400 by 300 points that say "Page n here".
Uint8List fourPages() {
  const count = 4;
  final kids = [for (var i = 0; i < count; i++) '${3 + i * 2} 0 R'].join(' ');
  return buildPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [$kids] /Count $count /MediaBox [0 0 400 300] '
        '/Resources << /Font << /F << /Type /Font /Subtype /Type1 '
        '/BaseFont /Courier >> >> >> >>',
    for (var i = 0; i < count; i++) ...[
      '<< /Type /Page /Parent 2 0 R /Contents ${4 + i * 2} 0 R >>',
      stream('BT /F 20 Tf 20 240 Td (Page $i here) Tj ET'),
    ],
  ]);
}

/// Lets the engine work until [isDone].
Future<void> waitFor(WidgetTester tester, bool Function() isDone) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 200 && !isDone(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
    }
  });
  await tester.pump();
  expect(isDone(), isTrue, reason: 'It took too long.');
}

Future<void> pumpPdf(WidgetTester tester, Widget view) => tester.runAsync(
  () => tester.pumpWidget(
    Directionality(textDirection: TextDirection.ltr, child: view),
  ),
);

/// Shows a document in a view of 800 by 600.
Future<PdfViewController> showPdf(
  WidgetTester tester,
  Widget Function(PdfSourceRef source, PdfViewController controller) build, {
  required bool Function(PdfViewController controller) isReady,
  PdfSourceRef? source,
}) async {
  tester.view
    ..physicalSize = const Size(800, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = PdfViewController();
  addTearDown(controller.dispose);
  await pumpPdf(
    tester,
    build(source ?? PdfSourceRef.bytes(fourPages()), controller),
  );
  await waitFor(tester, () => isReady(controller));
  return controller;
}
