import 'dart:ui';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';
import 'view_tester.dart';

Future<int> _pixel(PdfDocument document, Offset at) async {
  final size = await document.pageSize(0);
  final image = await document.render(0, width: size.width.round() * 2);
  final data = await image.toByteData();
  final place = ((at.dy * 2).floor() * image.width + (at.dx * 2).floor()) * 4;
  image.dispose();
  return (data?.getUint32(place) ?? 0) >> 8;
}

/// Lets the engine answer and the view settle.
Future<void> _rest(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
    }
  });
}

Future<List<PdfAnnotation>> _read(
  WidgetTester tester,
  PdfViewController controller,
) async =>
    await tester.runAsync(() async => controller.document?.annotations(0)) ??
    const [];

/// Four pages of 400 by 300 points at two pixels to the point.
Future<PdfViewController> _show(WidgetTester tester) async {
  final controller = await showPdf(
    tester,
    (source, controller) => PdfView(
      source,
      controller: controller,
      editing: const PdfEditing(author: 'Fox'),
    ),
    isReady: (controller) => controller.isReady,
  );
  await _rest(tester);
  return controller;
}

void main() {
  const red = Color(0xFFFF0000);

  group('a document', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<PdfDocument> open(Uint8List bytes) =>
        PdfDocument.open(PdfSourceRef.bytes(bytes));

    test('is drawn on, and keeps what was drawn', () async {
      final document = await open(onePage(''));
      final ink = await document.addAnnotation(
        PdfAnnotationKind.ink,
        page: 0,
        strokes: const [
          [10, 10, 40, 10, 60, 10],
          [10, 20, 60, 20],
        ],
        color: red,
        lineWidth: 4,
        author: 'Fox',
      );
      expect(ink?.boxes, [10, 10, 60, 20]);
      expect(ink?.strokes.length, 2);
      expect(ink?.lineWidth, 4);
      expect(await _pixel(document, const Offset(30, 10)), 0xFF0000);
      expect(await _pixel(document, const Offset(30, 15)), 0xFFFFFF);
      expect(await _pixel(document, const Offset(30, 20)), 0xFF0000);
      final box = await document.addAnnotation(
        PdfAnnotationKind.rectangle,
        page: 0,
        boxes: const [80, 10, 120, 40],
        color: red,
        fillColor: const Color(0xFF00FF00),
      );
      expect(box?.fillColor, 0xFF00FF00);
      expect(await _pixel(document, const Offset(80, 25)), 0xFF0000);
      expect(await _pixel(document, const Offset(100, 25)), 0x00FF00);
      await document.addAnnotation(
        PdfAnnotationKind.ellipse,
        page: 0,
        boxes: const [130, 10, 170, 40],
        color: red,
      );
      expect(await _pixel(document, const Offset(130.2, 25)), 0xFF0000);
      expect(await _pixel(document, const Offset(131, 11)), 0xFFFFFF);
      expect(await _pixel(document, const Offset(150, 25)), 0xFFFFFF);
      for (final kind in [PdfAnnotationKind.line, PdfAnnotationKind.arrow]) {
        await document.addAnnotation(
          kind,
          page: 0,
          strokes: const [
            [10, 70, 100, 70],
          ],
          color: red,
        );
      }
      expect(await _pixel(document, const Offset(50, 70)), 0xFF0000);
      // The head of the arrow.
      expect(await _pixel(document, const Offset(94, 73.3)), isNot(0xFFFFFF));

      final all = await document.annotations(0);
      final again = await open(await document.save());
      expect(await again.annotations(0), all);
      expect(
        [for (final one in all) one.kind],
        [
          PdfAnnotationKind.ink,
          PdfAnnotationKind.rectangle,
          PdfAnnotationKind.ellipse,
          PdfAnnotationKind.line,
          PdfAnnotationKind.arrow,
        ],
      );
      final moved = await again.moveAnnotation(all[1], const Offset(0, 50));
      expect(moved?.boxes, [80, 60, 120, 90]);
      expect(await _pixel(again, const Offset(100, 25)), 0xFFFFFF);
      expect(await _pixel(again, const Offset(100, 75)), 0x00FF00);
      await again.updateAnnotation(all.first, color: const Color(0xFF0000FF));
      expect(await _pixel(again, const Offset(30, 10)), 0x0000FF);
      await again.undo();
      await again.undo();
      expect(await again.annotations(0), all);
      await document.close();
      await again.close();
    });

    test('is drawn on at the right place when it is turned', () async {
      final document = await open(onePage('', page: '/Rotate 90'));
      final all = [
        await document.addAnnotation(
          PdfAnnotationKind.rectangle,
          page: 0,
          boxes: const [10, 20, 30, 80],
          color: red,
        ),
        await document.addAnnotation(
          PdfAnnotationKind.arrow,
          page: 0,
          strokes: const [
            [50, 100, 50, 180],
          ],
          color: red,
        ),
      ];
      expect(all.first?.boxes, [10, 20, 30, 80]);
      expect(all.last?.strokes, [
        [50, 100, 50, 180],
      ]);
      expect(await _pixel(document, const Offset(30, 50)), 0xFF0000);
      expect(await _pixel(document, const Offset(50, 140)), 0xFF0000);
      await document.close();
    });

    test('takes nothing without a place', () async {
      final document = await open(onePage(''));
      for (final kind in PdfAnnotationKind.values) {
        if (kind == PdfAnnotationKind.other) continue;
        expect(await document.addAnnotation(kind, page: 0), isNull);
      }
      expect(document.canUndo, isFalse);
      await document.close();
    });
  });

  testWidgets('a finger draws, and the page stays', (tester) async {
    final controller = await _show(tester);
    controller
      ..markMode = PdfAnnotationKind.ink
      ..markColor = red
      ..lineWidth = 3;
    await tester.pump();
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -160));
    // Right after the first, so it is the same ink.
    await tester.dragFrom(const Offset(240, 300), const Offset(0, -160));
    await _rest(tester);
    expect(controller.offset, Offset.zero);
    var all = await _read(tester, controller);
    expect(all.single.kind, PdfAnnotationKind.ink);
    expect(all.single.strokes.length, 2);
    expect(all.single.author, 'Fox');
    expect(all.single.lineWidth, 3);
    final [left, top, right, bottom] = all.single.bounds;
    expect(left, moreOrLessEquals(100, epsilon: 0.1));
    expect(right, moreOrLessEquals(120, epsilon: 0.1));
    expect(top, moreOrLessEquals(70, epsilon: 0.1));
    expect(bottom, moreOrLessEquals(150, epsilon: 0.1));

    // A tap leaves a dot.
    await tester.tapAt(const Offset(500, 300));
    await _rest(tester);
    all = await _read(tester, controller);
    expect(all.last.strokes.last, [250, 150]);

    controller.markMode = null;
    await tester.pump();
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -160));
    await _rest(tester);
    expect(controller.offset.dy, greaterThan(50));
  });

  testWidgets('shapes go from corner to corner, and two fingers zoom', (
    tester,
  ) async {
    final controller = await _show(tester);
    controller.markMode = PdfAnnotationKind.rectangle;
    await tester.pump();
    // Up and to the left.
    await tester.dragFrom(const Offset(400, 400), const Offset(-200, -100));
    await _rest(tester);
    final all = await _read(tester, controller);
    expect(all.single.boxes, [100, 150, 200, 200]);

    final first = await tester.startGesture(const Offset(300, 300));
    await first.moveBy(const Offset(-30, 0));
    final second = await tester.startGesture(
      const Offset(500, 300),
      pointer: 7,
    );
    for (var i = 0; i < 10; i++) {
      await first.moveBy(const Offset(-10, 0));
      await second.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await first.up();
    await second.up();
    await _rest(tester);
    expect(controller.zoom, greaterThan(1.2));
    expect(await _read(tester, controller), hasLength(1));
  });

  testWidgets('fingers move the page once a pen draws', (tester) async {
    final controller = await _show(tester);
    controller.markMode = PdfAnnotationKind.ink;
    await tester.pump();
    await tester.dragFrom(
      const Offset(200, 300),
      const Offset(100, 0),
      kind: PointerDeviceKind.stylus,
    );
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -160));
    await _rest(tester);
    expect(await _read(tester, controller), hasLength(1));
    expect(controller.offset.dy, greaterThan(50));
  });

  testWidgets('a drawing is selected on its line, moved and removed', (
    tester,
  ) async {
    final controller = await _show(tester);
    controller.markMode = PdfAnnotationKind.ellipse;
    await tester.pump();
    await tester.dragFrom(const Offset(200, 200), const Offset(200, 200));
    await _rest(tester);
    controller.markMode = null;
    await tester.pump();

    Future<void> tap(Offset at) async {
      await tester.tapAt(at);
      // It could have been a double tap.
      await tester.pump(const Duration(milliseconds: 400));
      await _rest(tester);
    }

    // There is nothing in the middle.
    await tap(const Offset(300, 300));
    expect(controller.selectedAnnotation, isNull);
    await tap(const Offset(200, 300));
    expect(
      controller.selectedAnnotation?.kind,
      PdfAnnotationKind.ellipse,
    );
    expect(find.text('Delete'), findsOneWidget);
    await tester.dragFrom(const Offset(300, 300), const Offset(100, 40));
    // It is there at once, not only when the document has changed.
    expect(controller.selectedAnnotation?.boxes, [150, 120, 250, 220]);
    await _rest(tester);
    expect(controller.offset, Offset.zero);
    final moved = await _read(tester, controller);
    expect(moved.single.boxes, [150, 120, 250, 220]);
    expect(controller.selectedAnnotation?.boxes, moved.single.boxes);
    await tester.tap(find.text('Delete'));
    await _rest(tester);
    expect(await _read(tester, controller), isEmpty);
  });
}
