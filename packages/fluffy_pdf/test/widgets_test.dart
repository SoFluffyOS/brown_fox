import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';
import 'view_tester.dart';

/// Three pages with a table of contents.
Uint8List _book() => buildPdf([
  '<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R >>',
  '<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 '
      '/MediaBox [0 0 400 300] >>',
  for (var i = 0; i < 3; i++) '<< /Type /Page /Parent 2 0 R >>',
  '<< /First 7 0 R /Last 8 0 R >>',
  '<< /Title (One) /Parent 6 0 R /Next 8 0 R /Dest [3 0 R /Fit] '
      '/First 9 0 R /Last 9 0 R >>',
  '<< /Title (Two) /Parent 6 0 R /Dest [5 0 R /XYZ 0 200 0] >>',
  '<< /Title (One and a half) /Parent 7 0 R /Dest [4 0 R /Fit] >>',
]);

Future<PdfViewController> _show(
  WidgetTester tester,
  Widget Function(PdfViewController controller) build,
) => showPdf(
  tester,
  (source, controller) => Column(
    children: [
      Expanded(child: PdfView(source, controller: controller)),
      SizedBox(height: 200, child: Center(child: build(controller))),
    ],
  ),
  source: PdfSourceRef.bytes(_book()),
  isReady: (controller) => controller.isReady,
);

void main() {
  testWidgets('the outline opens and leads to pages', (tester) async {
    final controller = await _show(tester, PdfOutline.new);
    await waitFor(tester, () => find.text('Two').evaluate().isNotEmpty);
    expect(find.text('One and a half'), findsNothing);
    // The arrow is before the title.
    final title = tester.getRect(find.text('One'));
    await tester.tapAt(title.centerLeft - const Offset(18, 0));
    await tester.pump();
    await tester.tap(find.text('One and a half'));
    expect(controller.page, 1);
    await tester.tap(find.text('Two'));
    expect(controller.page, 2);
  });

  testWidgets('thumbnails show pages and lead to them', (tester) async {
    final controller = await _show(
      tester,
      (controller) => PdfThumbnails(
        controller,
        scrollDirection: Axis.horizontal,
      ),
    );
    bool isDrawn() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .every((widget) => widget.image != null);
    expect(find.byType(PdfThumbnail), findsNWidgets(3));
    await waitFor(tester, isDrawn);
    await tester.tap(find.text('3'));
    expect(controller.page, 2);
  });

  testWidgets('the slider goes where it is let go', (tester) async {
    final controller = await _show(tester, PdfPageSlider.new);
    expect(find.text('1 / 3'), findsOneWidget);
    final bar = tester.getRect(
      find.descendant(
        of: find.byType(PdfPageSlider),
        matching: find.byType(CustomPaint),
      ),
    );
    final drag = await tester.startGesture(bar.centerLeft);
    await drag.moveTo(bar.center);
    await drag.moveTo(bar.centerRight - const Offset(10, 0));
    await tester.pump();
    expect(find.text('3 / 3'), findsOneWidget);
    expect(controller.page, 0);
    await drag.up();
    expect(controller.page, 2);
  });

  testWidgets('the page number can be typed', (tester) async {
    final controller = await _show(tester, PdfPageField.new);
    await tester.enterText(find.byType(EditableText), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(controller.page, 1);
    await tester.enterText(find.byType(EditableText), '99');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(controller.page, 2);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('the password form opens a document', (tester) async {
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        passwordBuilder: PdfPasswordForm.builder,
      ),
      source: const PdfSourceRef.file('test/fixtures/locked.pdf'),
      isReady: (_) => find.byType(PdfPasswordForm).evaluate().isNotEmpty,
    );
    await tester.enterText(find.byType(EditableText), 'wrong');
    await tester.tap(find.text('Open'));
    await waitFor(
      tester,
      () => find.text('That is not the password.').evaluate().isNotEmpty,
    );
    await tester.enterText(find.byType(EditableText), 'secret');
    await tester.tap(find.text('Open'));
    await waitFor(tester, () => controller.isReady);
  });
}
