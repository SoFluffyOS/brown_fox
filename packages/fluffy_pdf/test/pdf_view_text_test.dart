import 'dart:ui' as ui;

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/view/pdf_surface.dart';
import 'package:fluffy_pdf/src/view/selection_handles.dart';
import 'package:fluffy_pdf/src/view/view_scrollbar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

/// Four pages of 400 by 300 points, as wide as the test view is at half size.
/// Each says "Page n here" at the top and "needle" on two of them.
Uint8List _document() {
  const count = 4;
  final kids = [for (var i = 0; i < count; i++) '${3 + i * 2} 0 R'].join(' ');
  return buildPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [$kids] /Count $count /MediaBox [0 0 400 300] '
        '/Resources << /Font << /F << /Type /Font /Subtype /Type1 '
        '/BaseFont /Courier >> >> >> >>',
    for (var i = 0; i < count; i++) ...[
      '<< /Type /Page /Parent 2 0 R /Contents ${4 + i * 2} 0 R /Annots ['
          '<< /Subtype /Link /Rect [20 20 120 40] '
          '/A << /S /URI /URI (https://example.com/$i) >> >>] >>',
      stream(
        'BT /F 20 Tf 20 240 Td (Page $i here) Tj '
        '0 -40 Td (${i.isOdd ? 'A needle' : 'Only hay'}) Tj ET',
      ),
    ],
  ]);
}

Future<void> _settle(WidgetTester tester, bool Function() isDone) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 150 && !isDone(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  await tester.pump();
  expect(isDone(), isTrue, reason: 'It took too long.');
}

/// Lets the engine answer what was asked.
Future<void> _wait(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

Future<PdfViewController> _show(
  WidgetTester tester, {
  bool isDark = false,
  void Function(String uri)? onLink,
}) async {
  tester.view
    ..physicalSize = const Size(800, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = PdfViewController();
  addTearDown(controller.dispose);
  final source = PdfSourceRef.bytes(_document());
  await tester.runAsync(
    () => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          child: PdfView(
            source,
            controller: controller,
            isDark: isDark,
            onLink: onLink,
          ),
        ),
      ),
    ),
  );
  await _settle(tester, () => controller.isReady);
  await _wait(tester);
  return controller;
}

/// The middle of letter [index] of "Page n here", which is 12 points wide.
Offset _letter(int index) => Offset((20 + 12 * index + 6) * 2, 54 * 2);

Future<String> _selected(
  WidgetTester tester,
  PdfViewController controller,
) async => await tester.runAsync(controller.selectedText) ?? 'nothing';

void main() {
  testWidgets('a long press selects a word, and handles extend it', (
    tester,
  ) async {
    final controller = await _show(tester);
    final press = await tester.startGesture(_letter(8));
    await tester.pump(const Duration(milliseconds: 600));
    await _settle(tester, () => controller.hasSelection);
    await press.up();
    await tester.pump();
    expect(await _selected(tester, controller), 'here');
    expect(find.byType(SelectionHandle), findsNWidgets(2));
    expect(find.text('Copy'), findsOneWidget);

    final start = tester.getRect(find.byType(SelectionHandle).first);
    final drag = await tester.startGesture(
      start.topRight + const Offset(-8, 8),
    );
    await drag.moveBy(const Offset(-30, 0));
    await drag.moveBy(const Offset(-18, 0));
    await tester.pump();
    expect(find.text('Copy'), findsNothing);
    await drag.up();
    await tester.pump();
    expect(await _selected(tester, controller), '0 here');

    await tester.tapAt(const Offset(400, 560));
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.hasSelection, isFalse);
    expect(find.byType(SelectionHandle), findsNothing);
  });

  testWidgets('the toolbar copies', (tester) async {
    final controller = await _show(tester);
    var copied = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'].toString();
        }
        return null;
      },
    );
    await tester.longPressAt(_letter(1));
    await _settle(tester, () => find.text('Copy').evaluate().isNotEmpty);
    await tester.tap(find.text('Select all'));
    await _wait(tester);
    await tester.tap(find.text('Copy'));
    await _settle(tester, () => copied.isNotEmpty);
    expect(copied, startsWith('Page 0 here\nOnly hay\nPage 1 here\nA needle'));
    expect(copied, endsWith('Page 3 here\nA needle'));
    expect(controller.hasSelection, isTrue);
  });

  testWidgets('a mouse selects by dragging and does not scroll', (
    tester,
  ) async {
    final controller = await _show(tester);
    final mouse = await tester.startGesture(
      _letter(5) - const Offset(8, 0),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(10, 0));
    await _wait(tester);
    await mouse.moveTo(_letter(8) + const Offset(8, 0));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    expect(await _selected(tester, controller), '0 he');
    expect(controller.page, 0);
    expect(find.byType(SelectionHandle), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(controller.hasSelection, isFalse);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('dragging at the edge scrolls on to the next page', (
    tester,
  ) async {
    final controller = await _show(tester);
    final mouse = await tester.startGesture(
      _letter(5),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(10, 0));
    await _wait(tester);
    await mouse.moveTo(const Offset(400, 595));
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _wait(tester);
    await mouse.up();
    await tester.pump();
    expect(controller.page, greaterThan(0));
    expect(await _selected(tester, controller), contains('Page 1 here'));
  });

  testWidgets('searches, marks and goes through the matches', (tester) async {
    final controller = await _show(tester);
    await tester.runAsync(() => controller.search('NEEDLE'));
    await tester.pump();
    expect([for (final match in controller.matches) match.page], [1, 3]);
    expect((controller.currentMatch, controller.isSearching), (0, false));
    expect(controller.page, 1);
    controller.nextMatch();
    await tester.pump();
    expect((controller.currentMatch, controller.page), (1, 3));
    controller.nextMatch();
    await tester.pump();
    expect((controller.currentMatch, controller.page), (0, 1));

    // From the third page on, the match on the last page comes first.
    controller.jumpToPage(2);
    await tester.pump();
    await tester.runAsync(() => controller.search('needle'));
    expect([for (final match in controller.matches) match.page], [1, 3]);
    expect(controller.currentMatch, 1);

    controller.clearSearch();
    expect(controller.matches, isEmpty);
  });

  testWidgets('closing the view ends a search quietly', (tester) async {
    final controller = await _show(tester);
    await tester.runAsync(() async {
      final search = controller.search('needle');
      await tester.pumpWidget(const SizedBox());
      await search;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(tester.takeException(), isNull);
    expect(controller.matches, isEmpty);
  });

  testWidgets('a new search replaces the one before', (tester) async {
    final controller = await _show(tester);
    await tester.runAsync(() async {
      final first = controller.search('needle');
      await controller.search('hay');
      await first;
    });
    expect([for (final match in controller.matches) match.page], [0, 2]);
    expect(controller.isSearching, isFalse);
  });

  testWidgets('screen readers get the lines and the links', (tester) async {
    final semantics = tester.ensureSemantics();
    String? opened;
    await _show(tester, onLink: (uri) => opened = uri);
    await _wait(tester);
    await _wait(tester);
    expect(find.semantics.byLabel('Page 0 here'), findsOne);
    final link = find.semantics.byLabel('https://example.com/0');
    expect(link, findsOne);
    tester.semantics.tap(link);
    expect(opened, 'https://example.com/0');
    semantics.dispose();
  });

  testWidgets('keys scroll', (tester) async {
    final controller = await _show(tester);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    expect(controller.page, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(controller.page, 0);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the scrollbar drags and fades', (tester) async {
    final controller = await _show(tester);
    controller.jumpToPage(1);
    await tester.pump();
    final bar = tester.getRect(
      find.descendant(
        of: find.byType(ViewScrollbar),
        matching: find.byType(IgnorePointer),
      ),
    );
    await tester.dragFrom(bar.center, const Offset(0, 500));
    await tester.pump();
    expect(controller.page, 3);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    final opacity = tester.widget<AnimatedOpacity>(
      find.descendant(
        of: find.byType(ViewScrollbar),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(opacity.opacity, 0);
  });

  testWidgets('the scrollbar shows without an animation', (tester) async {
    final controller = await _show(tester);
    controller.jumpToPage(1);
    await tester.pump();
    await tester.pump();
    final fade = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(ViewScrollbar),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fade.opacity.value, 1);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('pages can be dark', (tester) async {
    await _show(tester, isDark: true);
    final boundary = tester.renderObject<RenderPdfSurface>(
      find.byType(PdfSurface),
    );
    final layer = boundary.debugLayer;
    expect(layer, isA<OffsetLayer>());
    if (layer is! OffsetLayer) return;
    final light = await tester.runAsync(() async {
      final image = await layer.toImage(const Rect.fromLTWH(0, 0, 800, 600));
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data?.getUint8((300 * 800 + 700) * 4);
    });
    expect(light, lessThan(40));
  });

  testWidgets('pages out of sight are dropped when memory runs low', (
    tester,
  ) async {
    final controller = await _show(tester);
    final viewport = tester
        .widget<PdfSurface>(find.byType(PdfSurface))
        .viewport;
    await _settle(tester, () => viewport?.held.length == 2);

    tester.binding.handleMemoryPressure();
    expect(viewport?.held, [0]);
    await _wait(tester);
    expect(viewport?.held, [0]);
    expect(controller.isReady, isTrue);

    // Further on, pages are loaded ahead again.
    controller.jumpToPage(2);
    await tester.pump();
    await _settle(tester, () => viewport?.held.length == 3);
  });
}
