import 'dart:async';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'view_tester.dart';

void main() {
  testWidgets('stops at each page and turns it with a swipe', (tester) async {
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        scrollDirection: Axis.horizontal,
        isPaged: true,
      ),
      isReady: (controller) => controller.isReady,
    );
    // 400 by 300 points fill the view of 800 by 600.
    expect(controller.toView(0, Offset.zero), Offset.zero);

    await tester.flingFrom(const Offset(600, 300), const Offset(-200, 0), 1500);
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    expect(controller.toView(1, Offset.zero), Offset.zero);

    // Too short and slow to turn it.
    await tester.timedDragFrom(
      const Offset(600, 300),
      const Offset(-120, 0),
      const Duration(seconds: 2),
    );
    await tester.pumpAndSettle();
    expect(controller.toView(1, Offset.zero), Offset.zero);

    // A quick swipe never skips one.
    await tester.flingFrom(const Offset(700, 300), const Offset(-600, 0), 9000);
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.page, 1);
  });

  testWidgets('goes to the left in right-to-left documents', (tester) async {
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        scrollDirection: Axis.horizontal,
        readingDirection: TextDirection.rtl,
        isPaged: true,
      ),
      isReady: (controller) => controller.isReady,
    );
    expect(controller.page, 0);
    expect(controller.toView(0, Offset.zero), Offset.zero);
    await tester.flingFrom(const Offset(200, 300), const Offset(200, 0), 1500);
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.page, 2);
  });

  testWidgets('a turn of the wheel turns one page', (tester) async {
    final controller = await showPdf(
      tester,
      (source, controller) =>
          PdfView(source, controller: controller, isPaged: true),
      isReady: (controller) => controller.isReady,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(const Offset(400, 300));
    for (var i = 0; i < 5; i++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
    expect(controller.page, 1);
  });

  testWidgets('a zoomed page can be moved but stays the same', (tester) async {
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        scrollDirection: Axis.horizontal,
        isPaged: true,
        initialPage: 1,
      ),
      isReady: (controller) => controller.isReady,
    );
    controller.setZoom(2);
    await tester.pump();
    await tester.timedDragFrom(
      const Offset(400, 300),
      const Offset(-100, -50),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    final corner = controller.toView(1, Offset.zero) ?? Offset.zero;
    expect(corner.dx, lessThan(-400));
    expect(corner.dy, lessThan(-300));
  });

  testWidgets('keeps the page when the layout changes', (tester) async {
    Widget build(PdfSourceRef source, PdfViewController controller) => PdfView(
      source,
      controller: controller,
      initialPage: 2,
      spread: _spread,
      scrollDirection: _axis,
    );
    _spread = PdfSpread.single;
    _axis = Axis.vertical;
    final source = PdfSourceRef.bytes(fourPages());
    final controller = await showPdf(
      tester,
      build,
      source: source,
      isReady: (controller) => controller.isReady,
    );
    expect(controller.page, 2);
    _axis = Axis.horizontal;
    await pumpPdf(tester, build(source, controller));
    expect(controller.page, 2);
    _spread = PdfSpread.double;
    await pumpPdf(tester, build(source, controller));
    expect(controller.page, 2);
    expect(controller.toView(3, Offset.zero)?.dy, 151.5);
    unawaited(controller.previousPage());
    await tester.pumpAndSettle();
    expect(controller.page, 0);
  });

  testWidgets('says where taps are and builds over pages', (tester) async {
    final taps = <(int, Offset)>[];
    final zooms = <double>[];
    PdfDocument? document;
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        minZoom: 0.5,
        hasDoubleTapZoom: false,
        isSelectable: false,
        onReady: (value) => document = value,
        onTap: (page, at) => taps.add((page, at)),
        onZoomChanged: zooms.add,
        pageOverlayBuilder: (context, page) => Align(
          alignment: Alignment.topLeft,
          child: Text('over $page', textDirection: TextDirection.ltr),
        ),
      ),
      isReady: (controller) => controller.isReady,
    );
    expect(document?.pageCount, 4);
    expect(find.text('over 0'), findsOneWidget);
    expect(find.text('over 2'), findsNothing);
    await tester.tapAt(const Offset(300, 200));
    await waitFor(tester, () => taps.isNotEmpty);
    expect(taps, [(0, const Offset(150, 100))]);
    controller.setZoom(0.1);
    await tester.pump();
    expect(controller.zoom, 0.5);
    expect(zooms, [0.5]);
    // In the middle, since it is narrower than the view.
    expect(controller.toView(0, Offset.zero), const Offset(200, 0));
    expect(controller.toPage(const Offset(200, 0)), (0, Offset.zero));
    expect(controller.toPage(const Offset(100, 0)), isNull);
  });

  testWidgets('asks for the password until it is right', (tester) async {
    final asked = <bool>[];
    void Function(String)? answer;
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        passwordBuilder: (context, {required isWrong, required open}) {
          asked.add(isWrong);
          answer = open;
          return const SizedBox.expand();
        },
      ),
      source: const PdfSourceRef.file('test/fixtures/locked.pdf'),
      isReady: (_) => asked.isNotEmpty,
    );
    expect(asked, [false]);
    answer?.call('nope');
    await waitFor(tester, () => asked.length > 1);
    expect(asked.last, isTrue);
    answer?.call('secret');
    await waitFor(tester, () => controller.isReady);
    expect(controller.pageCount, 1);
  });
}

PdfSpread _spread = PdfSpread.single;
Axis _axis = Axis.vertical;
