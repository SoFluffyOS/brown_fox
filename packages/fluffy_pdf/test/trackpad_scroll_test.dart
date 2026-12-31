import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'view_tester.dart';

/// Moves the pages three times as far as the fingers, and glides 10 pixels a
/// frame until it is stopped.
final class _TripleScroll implements PdfTrackpadScroll {
  _TripleScroll(TickerProvider vsync, this._move) {
    _ticker = vsync.createTicker((_) => _move(const Offset(0, 10)));
  }

  final void Function(Offset delta) _move;
  late final Ticker _ticker;
  VoidCallback? _onRest;
  var isDisposed = false;

  bool get isGliding => _ticker.isActive;

  /// Ends the glide as if it had slowed down.
  void rest() {
    _ticker.stop();
    _onRest?.call();
  }

  @override
  void scroll(Offset delta) => _move(delta * 3);

  @override
  void release(VoidCallback onRest) {
    _onRest = onRest;
    _ticker.start();
  }

  @override
  void stop() {
    _onRest = null;
    _ticker.stop();
  }

  @override
  void dispose() {
    isDisposed = true;
    _ticker.dispose();
  }
}

void main() {
  late _TripleScroll scroll;

  Future<PdfViewController> show(
    WidgetTester tester, {
    bool isPaged = false,
    bool hasOwnWay = true,
  }) => showPdf(
    tester,
    (source, controller) => PdfView(
      source,
      controller: controller,
      isPaged: isPaged,
      autofocus: true,
      trackpadScrollBuilder: switch (hasOwnWay) {
        true => (vsync, move) => scroll = _TripleScroll(vsync, move),
        false => null,
      },
    ),
    isReady: (controller) => controller.isReady,
  );

  /// Two fingers that move up by 20 pixels, and stay on the trackpad.
  Future<TestGesture> swipe(WidgetTester tester) async {
    const at = Offset(400, 300);
    final fingers = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await fingers.panZoomStart(at);
    await fingers.panZoomUpdate(at, pan: const Offset(0, -20));
    await tester.pump();
    return fingers;
  }

  Future<void> letGo(WidgetTester tester, TestGesture fingers) async {
    await fingers.panZoomEnd();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('an app scrolls with a trackpad its own way', (tester) async {
    final controller = await show(tester);
    final fingers = await swipe(tester);
    expect(controller.offset.dy, 60);

    await letGo(tester, fingers);
    expect(scroll.isGliding, isTrue);
    expect(controller.offset.dy, greaterThan(60));

    scroll.rest();
    final rested = controller.offset;
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.offset, rested);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(scroll.isDisposed, isTrue);
  });

  testWidgets('whatever else moves the pages stops the glide', (tester) async {
    final controller = await show(tester);
    final mouse = TestPointer(9, PointerDeviceKind.mouse)
      ..hover(const Offset(400, 300));
    final stops = <String, Future<void> Function()>{
      'a jump': () async => controller.jumpToPage(1),
      'a key': () => tester.sendKeyEvent(LogicalKeyboardKey.arrowDown),
      'the wheel': () =>
          tester.sendEventToBinding(mouse.scroll(const Offset(0, 5))),
      'a click': () => tester.tapAt(const Offset(400, 300)),
      'fingers that rest': () async {
        final fingers = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        await fingers.panZoomStart(const Offset(400, 300));
        await tester.pump();
      },
    };

    for (final MapEntry(key: name, value: stop) in stops.entries) {
      controller.jumpToPage(0);
      await letGo(tester, await swipe(tester));
      expect(scroll.isGliding, isTrue, reason: name);

      await stop();
      expect(scroll.isGliding, isFalse, reason: name);
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a glide is over at the end of the document', (tester) async {
    final controller = await show(tester);
    controller.jumpToOffset(const Offset(0, 1e6));
    final end = controller.offset;
    controller.jumpToOffset(end - const Offset(0, 85));

    await letGo(tester, await swipe(tester));
    expect(scroll.isGliding, isTrue);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.offset, end);
    expect(scroll.isGliding, isFalse);
  });

  testWidgets('a pinch zooms, and a finger drags, the way of the view', (
    tester,
  ) async {
    final controller = await show(tester);
    const at = Offset(400, 300);
    final fingers = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await fingers.panZoomStart(at);
    await fingers.panZoomUpdate(at, scale: 2);
    await tester.pump();
    expect(controller.zoom, 2);
    expect(controller.toPage(at)?.$2, const Offset(200, 150));
    await letGo(tester, fingers);
    scroll.rest();

    controller
      ..setZoom(1)
      ..jumpToPage(1);
    final before = controller.offset;
    final finger = await tester.startGesture(at);
    await finger.moveBy(const Offset(0, -50));
    await finger.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(controller.offset.dy - before.dy, lessThanOrEqualTo(70));
    await finger.up();
    expect(scroll.isGliding, isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('a view that stops at each page keeps its own way', (
    tester,
  ) async {
    final controller = await show(tester, isPaged: true);
    await letGo(tester, await swipe(tester));
    expect(scroll.isGliding, isFalse);
    await tester.pumpAndSettle();
    expect(controller.offset.dy, 0);
  });

  testWidgets(
    'without one, a glide ends once nobody can see it',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (
      tester,
    ) async {
      final controller = await show(tester, hasOwnWay: false);
      await tester.flingFrom(const Offset(400, 500), const Offset(0, -80), 900);
      await tester.pump(const Duration(milliseconds: 100));
      // A finger moves the pages once it is clear that it drags.
      expect(controller.offset.dy, greaterThan(80 - kPanSlop));

      final frames = await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
      );
      expect(frames, lessThan(60));
    },
  );

  testWidgets('Shift and the wheel move a zoomed page sideways', (
    tester,
  ) async {
    final controller = await show(tester);
    controller.setZoom(2);
    final before = controller.offset;
    final mouse = TestPointer(9, PointerDeviceKind.mouse)
      ..hover(const Offset(400, 300));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(controller.offset - before, const Offset(40, 0));
    await tester.pump(const Duration(seconds: 1));
  });
}
