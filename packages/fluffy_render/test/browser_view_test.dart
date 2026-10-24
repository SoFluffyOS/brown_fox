import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument makeDocument(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

Widget host(Widget child, {double width = 200, double height = 100}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

void main() {
  group('zoom', () {
    testWidgets('lays the page out for a narrower, shorter viewport', (
      tester,
    ) async {
      final document = makeDocument('<div style="height:500px"></div>');
      final controller = HtmlViewportController();
      await tester.pumpWidget(
        host(HtmlView(document: document, controller: controller)),
      );
      expect(document.layout.viewportWidth, 200);
      controller.zoom = 2;
      await tester.pump();
      expect(document.layout.viewportWidth, 100);
      expect(controller.viewportHeight, 50);
      expect(controller.maxScroll, 450);
    });

    testWidgets('a tap lands on what is drawn there', (tester) async {
      final document = makeDocument(
        '<a href="/near" style="display:block;height:30px">near</a>'
        '<a href="/far" style="display:block;height:30px">far</a>',
      );
      final controller = HtmlViewportController()..zoom = 2;
      final visited = <String>[];
      await tester.pumpWidget(
        host(
          HtmlView(
            document: document,
            controller: controller,
            onNavigate: visited.add,
          ),
        ),
      );
      // At 2x the second link spans widget pixels 60 to 120, below the
      // 100px viewport's first 60px.
      await tester.tapAt(const Offset(20, 80));
      await tester.pump();
      expect(visited, ['/far']);
    });

    testWidgets('the wheel moves by what the eye sees', (tester) async {
      final document = makeDocument('<div style="height:500px"></div>');
      final controller = HtmlViewportController()..zoom = 2;
      await tester.pumpWidget(
        host(HtmlView(document: document, controller: controller)),
      );
      final pointer = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(tester.getCenter(find.byType(HtmlView)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.pump();
      expect(controller.scrollY, 50);
    });

    test('zoom is kept within bounds', () {
      final controller = HtmlViewportController()..zoom = 100;
      expect(controller.zoom, HtmlViewportController.maxZoom);
      controller.zoom = 0.01;
      expect(controller.zoom, HtmlViewportController.minZoom);
    });
  });

  group('restoring the scroll', () {
    testWidgets('waits for the page to be tall enough', (tester) async {
      final document = makeDocument('<div style="height:500px"></div>');
      final controller = HtmlViewportController()..restoreScroll(300);
      expect(controller.scrollY, 0);
      await tester.pumpWidget(
        host(HtmlView(document: document, controller: controller)),
      );
      expect(controller.scrollY, 300);
    });

    test('a scroll by the user cancels it', () {
      final controller = HtmlViewportController()
        ..restoreScroll(300)
        ..scrollTo(0)
        ..updateExtent(1000, 100);
      expect(controller.scrollY, 0);
    });
  });

  group('keys and clicks for a host', () {
    testWidgets('a chord or function key passes to the host', (tester) async {
      final document = makeDocument('<div style="height:1000px"></div>');
      final controller = HtmlViewportController();
      final seen = <LogicalKeyboardKey>[];
      await tester.pumpWidget(
        host(
          Focus(
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) seen.add(event.logicalKey);
              return KeyEventResult.handled;
            },
            child: HtmlView(document: document, controller: controller),
          ),
        ),
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      expect(seen, contains(LogicalKeyboardKey.keyT));
      expect(seen, contains(LogicalKeyboardKey.f5));
      expect(seen, isNot(contains(LogicalKeyboardKey.pageDown)));
      await tester.pumpAndSettle();
      expect(controller.scrollY, 87.5);
    });

    testWidgets('a plain key stays in the page, Escape goes to the host', (
      tester,
    ) async {
      final document = makeDocument('<div style="height:1000px"></div>');
      final seen = <LogicalKeyboardKey>[];
      await tester.pumpWidget(
        host(
          Focus(
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) seen.add(event.logicalKey);
              return KeyEventResult.handled;
            },
            child: HtmlView(document: document),
          ),
        ),
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(seen, [LogicalKeyboardKey.escape]);
    });

    testWidgets('a middle click on a link asks for a background tab', (
      tester,
    ) async {
      final document = makeDocument(
        '<a href="/next" style="display:block;height:30px">go</a>',
      );
      final behind = <String>[];
      final followed = <String>[];
      await tester.pumpWidget(
        host(
          HtmlView(
            document: document,
            onNavigate: followed.add,
            onInteraction: (interaction) =>
                interaction.onBackgroundLink = behind.add,
          ),
        ),
      );
      final gesture = await tester.startGesture(
        const Offset(20, 10),
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await gesture.up();
      await tester.pump();
      expect(behind, ['/next']);
      expect(followed, isEmpty);
    });

    testWidgets('Ctrl click opens behind when the host is a browser', (
      tester,
    ) async {
      final document = makeDocument(
        '<a href="/next" style="display:block;height:30px">go</a>',
      );
      final behind = <String>[];
      final inspected = <int>[];
      await tester.pumpWidget(
        host(
          HtmlView(
            document: document,
            modifierInspects: false,
            onInspect: inspected.add,
            onInteraction: (interaction) =>
                interaction.onBackgroundLink = behind.add,
          ),
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(const Offset(20, 10));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(behind, ['/next']);
      expect(inspected, isEmpty);
    });
  });
}
