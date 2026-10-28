import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 200, height: 100, child: child),
  ),
);

const _tall = '<div style="height:2000px"></div>';

/// A script host that records the touch events and cancels the ones named
/// in [cancels].
final class _TouchPage implements ScriptHost {
  _TouchPage(this.atoms, this.cancels);

  final AtomTable atoms;
  final Set<String> cancels;
  final List<String> events = [];

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}

  @override
  void invokeWindowListeners(DomEvent event) {}

  @override
  void invokeListeners(DomEvent event) {
    final name = atoms.resolve(event.type);
    if (!name.startsWith('touch') || event.currentTarget != event.target) {
      return;
    }
    events.add(
      '$name${switch (event.cancelable) {
        true => '',
        false => ' (not cancelable)',
      }}',
    );
    if (cancels.contains(name)) event.defaultPrevented = true;
  }
}

/// A two-finger pan on the trackpad at [at], [steps] updates [stepTime]
/// apart, moving the fingers by [step] each time.
Future<void> _pan(
  WidgetTester tester,
  TestPointer pointer,
  Offset at, {
  required Offset step,
  int steps = 5,
  Duration stepTime = const Duration(milliseconds: 100),
  bool lift = true,
}) async {
  var time = Duration.zero;
  await tester.sendEventToBinding(pointer.panZoomStart(at, timeStamp: time));
  for (var index = 1; index <= steps; index++) {
    time += stepTime;
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: step * index.toDouble(), timeStamp: time),
    );
  }
  if (lift) {
    await tester.sendEventToBinding(pointer.panZoomEnd(timeStamp: time));
  }
  await tester.pump();
}

void main() {
  testWidgets('a two-finger pan on the trackpad scrolls with the fingers', (
    tester,
  ) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    // Slow enough that lifting the fingers leaves no momentum.
    await _pan(
      tester,
      pointer,
      const Offset(50, 50),
      step: const Offset(0, -20),
      stepTime: const Duration(seconds: 1),
    );
    expect(controller.scrollY, 100);
    await _pan(
      tester,
      pointer,
      const Offset(50, 50),
      step: const Offset(0, 10),
      stepTime: const Duration(seconds: 1),
    );
    expect(controller.scrollY, 50);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.scrollY, 50);
  });

  testWidgets('a flick keeps the page moving after the fingers lift', (
    tester,
  ) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await _pan(
      tester,
      pointer,
      const Offset(50, 50),
      step: const Offset(0, -20),
      stepTime: const Duration(milliseconds: 16),
    );
    expect(controller.scrollY, 100);
    await tester.pump(const Duration(milliseconds: 50));
    final coasting = controller.scrollY;
    expect(coasting, greaterThan(100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.scrollY, greaterThan(coasting));
    await tester.pumpAndSettle();
    final settled = controller.scrollY;
    expect(settled, lessThanOrEqualTo(controller.maxScroll));
    await tester.pump(const Duration(seconds: 1));
    expect(controller.scrollY, settled);
  });

  testWidgets(
    'the flick slows down on macOS and elsewhere alike',
    (tester) async {
      final document = _document(_tall);
      final controller = HtmlViewportController();
      await tester.pumpWidget(
        _host(HtmlView(document: document, controller: controller)),
      );
      final pointer = TestPointer(1, PointerDeviceKind.trackpad);
      await _pan(
        tester,
        pointer,
        const Offset(50, 50),
        step: const Offset(0, -10),
        stepTime: const Duration(milliseconds: 16),
      );
      var last = controller.scrollY;
      var lastStep = double.infinity;
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final step = controller.scrollY - last;
        expect(step, greaterThanOrEqualTo(0));
        expect(step, lessThanOrEqualTo(lastStep + 0.001));
        last = controller.scrollY;
        lastStep = step;
      }
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('touching the trackpad again stops the coasting page', (
    tester,
  ) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await _pan(
      tester,
      pointer,
      const Offset(50, 50),
      step: const Offset(0, -20),
      stepTime: const Duration(milliseconds: 16),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendEventToBinding(
      pointer.panZoomStart(const Offset(50, 50)),
    );
    final held = controller.scrollY;
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.scrollY, held);
    await tester.sendEventToBinding(pointer.panZoomEnd());
  });

  testWidgets('a pinch zooms through the host and does not scroll', (
    tester,
  ) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    final scales = <double>[];
    await tester.pumpWidget(
      _host(
        HtmlView(
          document: document,
          controller: controller,
          onPinch: scales.add,
        ),
      ),
    );
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(50, 50);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(
        at,
        pan: const Offset(0, -30),
        scale: 1.5,
        timeStamp: const Duration(milliseconds: 16),
      ),
    );
    await tester.sendEventToBinding(
      pointer.panZoomEnd(timeStamp: const Duration(milliseconds: 32)),
    );
    await tester.pumpAndSettle();
    expect(scales, [1.5]);
    expect(controller.scrollY, 0);
  });

  testWidgets('the pan scrolls the box under it first, then the page', (
    tester,
  ) async {
    final document = _document(
      '<div id="box" style="height:50px;overflow:auto">'
      '<div style="height:150px"></div></div>$_tall',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final box = document.byId('box');
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await _pan(
      tester,
      pointer,
      const Offset(20, 20),
      step: const Offset(0, -20),
      stepTime: const Duration(seconds: 1),
    );
    expect(document.layout.scrollOf(box).dy, 100);
    expect(controller.scrollY, 0);
    // The box is at its end, so the next pan moves the page.
    await _pan(
      tester,
      pointer,
      const Offset(20, 20),
      step: const Offset(0, -10),
      steps: 3,
      stepTime: const Duration(seconds: 1),
    );
    expect(document.layout.scrollOf(box).dy, 100);
    expect(controller.scrollY, 30);
  });

  testWidgets('momentum in a scroll box goes on to the page at its end', (
    tester,
  ) async {
    final document = _document(
      '<div id="box" style="height:50px;overflow:auto">'
      '<div style="height:150px"></div></div>$_tall',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final box = document.byId('box');
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await _pan(
      tester,
      pointer,
      const Offset(20, 20),
      step: const Offset(0, -15),
      steps: 4,
      stepTime: const Duration(milliseconds: 16),
    );
    expect(document.layout.scrollOf(box).dy, 60);
    await tester.pumpAndSettle();
    expect(document.layout.scrollOf(box).dy, 100);
    expect(controller.scrollY, greaterThan(0));
  });

  testWidgets('a horizontal pan scrolls a box that scrolls sideways', (
    tester,
  ) async {
    final document = _document(
      '<div id="box" style="width:100px;height:50px;overflow:auto">'
      '<div style="width:400px;height:20px"></div></div>$_tall',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await _pan(
      tester,
      pointer,
      const Offset(20, 20),
      step: const Offset(-20, 0),
      stepTime: const Duration(seconds: 1),
    );
    expect(document.layout.scrollOf(document.byId('box')).dx, 100);
  });

  testWidgets('a touch drag scrolls without clicking, a tap still clicks', (
    tester,
  ) async {
    final document = _document(
      '<a href="/next" style="display:block;height:2000px">go</a>',
    );
    final controller = HtmlViewportController();
    final visited = <String>[];
    await tester.pumpWidget(
      _host(
        HtmlView(
          document: document,
          controller: controller,
          onNavigate: visited.add,
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(50, 80));
    for (var step = 1; step <= 6; step++) {
      await gesture.moveBy(
        const Offset(0, -10),
        timeStamp: Duration(seconds: step),
      );
    }
    await gesture.up(timeStamp: const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(controller.scrollY, 60);
    expect(visited, isEmpty);
    await tester.tapAt(const Offset(50, 50));
    await tester.pump();
    expect(visited, ['/next']);
  });

  testWidgets('a touch flick coasts and a new touch stops it', (tester) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    await tester.flingFrom(const Offset(50, 90), const Offset(0, -60), 1500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final coasting = controller.scrollY;
    expect(coasting, greaterThan(60));
    final gesture = await tester.startGesture(const Offset(50, 50));
    final held = controller.scrollY;
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.scrollY, held);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse drag does not scroll the page', (tester) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final gesture = await tester.startGesture(
      const Offset(50, 80),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.scrollY, 0);
  });

  testWidgets('the wheel still scrolls and stops a coasting page', (
    tester,
  ) async {
    final document = _document(_tall);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final trackpad = TestPointer(1, PointerDeviceKind.trackpad);
    await _pan(
      tester,
      trackpad,
      const Offset(50, 50),
      step: const Offset(0, -20),
      stepTime: const Duration(milliseconds: 16),
    );
    await tester.pump(const Duration(milliseconds: 30));
    final mouse = TestPointer(2, PointerDeviceKind.mouse)
      ..hover(const Offset(50, 50));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
    final after = controller.scrollY;
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.scrollY, after);
  });

  testWidgets('the end of a pinch is reported and a plain pan reports none', (
    tester,
  ) async {
    final document = _document(_tall);
    var ends = 0;
    await tester.pumpWidget(
      _host(
        HtmlView(document: document, onPinch: (_) {}, onPinchEnd: () => ends++),
      ),
    );
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(50, 50);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(
        at,
        scale: 1.4,
        timeStamp: const Duration(milliseconds: 16),
      ),
    );
    await tester.sendEventToBinding(
      pointer.panZoomEnd(timeStamp: const Duration(milliseconds: 32)),
    );
    expect(ends, 1);
    await _pan(
      tester,
      pointer,
      at,
      step: const Offset(0, -10),
      stepTime: const Duration(seconds: 1),
    );
    expect(ends, 1);
    await tester.pumpAndSettle();
  });

  group('two-finger swipe', () {
    Future<List<PageSwipe>> swipe(
      WidgetTester tester,
      String html,
      Offset step, {
      int steps = 5,
      Offset at = const Offset(50, 50),
      HtmlViewportController? controller,
    }) async {
      final swipes = <PageSwipe>[];
      await tester.pumpWidget(
        _host(
          HtmlView(
            document: _document(html),
            controller: controller,
            onSwipe: swipes.add,
          ),
        ),
      );
      await _pan(
        tester,
        TestPointer(1, PointerDeviceKind.trackpad),
        at,
        step: step,
        steps: steps,
        stepTime: const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      return swipes;
    }

    testWidgets('right with the fingers is back, left is forward', (
      tester,
    ) async {
      final controller = HtmlViewportController();
      expect(
        await swipe(tester, _tall, const Offset(30, 0), controller: controller),
        [PageSwipe.right],
      );
      expect(controller.scrollY, 0);
      expect(
        await swipe(
          tester,
          _tall,
          const Offset(-30, 2),
          controller: controller,
        ),
        [PageSwipe.left],
      );
      expect(controller.scrollY, 0);
    });

    testWidgets('a short or mostly vertical pan is no swipe', (tester) async {
      expect(
        await swipe(tester, _tall, const Offset(10, 0), steps: 3),
        isEmpty,
      );
      final controller = HtmlViewportController();
      expect(
        await swipe(
          tester,
          _tall,
          const Offset(20, -20),
          controller: controller,
        ),
        isEmpty,
      );
      expect(controller.scrollY, greaterThan(0));
    });

    testWidgets('a box that scrolls sideways takes the pan, not the page', (
      tester,
    ) async {
      final document = _document(
        '<div id="box" style="width:100px;height:50px;overflow:auto">'
        '<div style="width:600px;height:20px"></div></div>$_tall',
      );
      final swipes = <PageSwipe>[];
      await tester.pumpWidget(
        _host(HtmlView(document: document, onSwipe: swipes.add)),
      );
      await _pan(
        tester,
        TestPointer(1, PointerDeviceKind.trackpad),
        const Offset(20, 20),
        step: const Offset(-30, 0),
        stepTime: const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(swipes, isEmpty);
      expect(document.layout.scrollOf(document.byId('box')).dx, 150);
    });
  });

  Future<void> dragUp(WidgetTester tester, Offset from, Offset by) async {
    final gesture = await tester.startGesture(from);
    for (var step = 1; step <= 6; step++) {
      await gesture.moveBy(
        by,
        timeStamp: Duration(seconds: step),
      );
    }
    await gesture.up(timeStamp: const Duration(seconds: 7));
    await tester.pumpAndSettle();
  }

  testWidgets('touch-action: none keeps a touch from scrolling the page', (
    tester,
  ) async {
    final document = _document(
      '<div style="height:2000px;touch-action:none"></div>',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    await dragUp(tester, const Offset(50, 80), const Offset(0, -10));
    expect(controller.scrollY, 0);
  });

  testWidgets('touch-action: pan-x stops a vertical drag, pan-y allows it', (
    tester,
  ) async {
    for (final (action, expected) in [('pan-x', 0.0), ('pan-y', 60.0)]) {
      final document = _document(
        '<div style="height:2000px;touch-action:$action"></div>',
      );
      final controller = HtmlViewportController();
      await tester.pumpWidget(
        _host(HtmlView(document: document, controller: controller)),
      );
      await dragUp(tester, const Offset(50, 80), const Offset(0, -10));
      expect(controller.scrollY, expected, reason: action);
    }
  });

  testWidgets('the touch-action of an ancestor limits what a child allows', (
    tester,
  ) async {
    final document = _document(
      '<div style="touch-action:pan-x"><div style="height:2000px;'
      'touch-action:pan-y"></div></div>',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    await dragUp(tester, const Offset(50, 80), const Offset(0, -10));
    expect(controller.scrollY, 0);
  });

  Future<(HtmlViewportController, _TouchPage)> touchPage(
    WidgetTester tester,
    Set<String> cancels,
  ) async {
    final document = _document('<div style="height:2000px"></div>');
    final page = _TouchPage(document.arena.atoms, cancels);
    document.scripts = page;
    document.arena.pointers.noteListener('touchstart');
    final arena = document.arena;
    for (var node = 0; node < arena.length; node++) {
      arena.stateFlags[node] |= StateFlags.hasListener;
    }
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    await dragUp(tester, const Offset(50, 80), const Offset(0, -10));
    return (controller, page);
  }

  testWidgets('a drag scrolls and the page hears touchmove, then touchend', (
    tester,
  ) async {
    final (controller, page) = await touchPage(tester, {});
    expect(controller.scrollY, 60);
    expect(page.events.first, 'touchstart');
    expect(page.events, contains('touchmove'));
    expect(page.events.last, 'touchend (not cancelable)');
  });

  testWidgets('a cancelled touchstart keeps the touch from scrolling', (
    tester,
  ) async {
    final (controller, _) = await touchPage(tester, {'touchstart'});
    expect(controller.scrollY, 0);
  });

  testWidgets('a cancelled touchmove keeps the touch from scrolling', (
    tester,
  ) async {
    final (controller, page) = await touchPage(tester, {'touchmove'});
    expect(controller.scrollY, 0);
    expect(page.events.where((event) => event == 'touchmove'), hasLength(5));
  });
}
