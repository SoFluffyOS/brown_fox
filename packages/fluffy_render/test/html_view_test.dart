import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument makeDocument(String html, {String css = ''}) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  if (css.isNotEmpty) document.extraSheets.add(css);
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
  testWidgets('lays out to the available size and reports content height', (
    tester,
  ) async {
    final document = makeDocument('<div style="height:500px"></div>');
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      host(HtmlView(document: document, controller: controller)),
    );
    expect(document.layout.viewportWidth, 200);
    expect(controller.contentHeight, 500);
    expect(controller.maxScroll, 400);
  });

  testWidgets('the wheel scrolls within bounds', (tester) async {
    final document = makeDocument('<div style="height:500px"></div>');
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      host(HtmlView(document: document, controller: controller)),
    );
    final center = tester.getCenter(find.byType(HtmlView));
    final pointer = TestPointer(1, PointerDeviceKind.mouse)..hover(center);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 150)));
    await tester.pump();
    expect(controller.scrollY, 150);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 1000)));
    await tester.pump();
    expect(controller.scrollY, 400);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -5000)));
    await tester.pump();
    expect(controller.scrollY, 0);
  });

  testWidgets('tapping a link navigates', (tester) async {
    final document = makeDocument(
      '<a id="l" href="/next" style="display:block;height:30px">go</a>',
    );
    final visited = <String>[];
    await tester.pumpWidget(
      host(HtmlView(document: document, onNavigate: visited.add)),
    );
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    expect(visited, ['/next']);
  });

  testWidgets('document changes relayout', (tester) async {
    final document = makeDocument(
      '<!doctype html><div id="a" style="height:50px"></div>',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      host(HtmlView(document: document, controller: controller)),
    );
    expect(controller.contentHeight, 50);
    document.arena.setAttribute(
      document.byId('a'),
      document.arena.atoms.intern('style'),
      'height:300px',
    );
    document.notifyChanged();
    await tester.pump();
    expect(controller.contentHeight, 300);
  });

  testWidgets('hover applies :hover styles and repaints', (tester) async {
    final document = makeDocument(
      '<div id="a" style="height:50px"></div>',
      css: '#a:hover { background: red }',
    );
    await tester.pumpWidget(host(HtmlView(document: document)));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(500, 500));
    await gesture.moveTo(const Offset(20, 20));
    await tester.pump();
    final a = document.byId('a');
    expect(document.styles.styleOf(a).backgroundColor, 0xFFFF0000);
  });

  testWidgets('keyboard scrolls when nothing is focused', (tester) async {
    final document = makeDocument('<div style="height:1000px"></div>');
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      host(HtmlView(document: document, controller: controller)),
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(controller.scrollY, 87.5);
  });

  testWidgets('Cmd+Down and Cmd+Up scroll to the end and the start, Option '
      'pages, and Cmd+Left leaves the page alone', (tester) async {
    final document = makeDocument('<div style="height:1000px"></div>');
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      host(HtmlView(document: document, controller: controller)),
    );
    await tester.tapAt(const Offset(20, 20));
    Future<void> press(
      LogicalKeyboardKey key,
      LogicalKeyboardKey modifier,
    ) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.metaLeft);
    expect(controller.maxScroll, greaterThan(500));
    expect(controller.scrollY, controller.maxScroll);
    await press(LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.metaLeft);
    expect(controller.scrollY, 0);
    await press(LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.altLeft);
    expect(controller.scrollY, 87.5);
    await press(LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.altLeft);
    expect(controller.scrollY, 0);
    final before = controller.scrollY;
    await press(LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.metaLeft);
    expect(controller.scrollY, before);
  });
}
