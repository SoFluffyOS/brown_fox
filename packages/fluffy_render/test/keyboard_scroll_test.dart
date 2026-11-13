import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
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

Future<({HtmlViewportController view, InteractionController page})> _show(
  WidgetTester tester,
  String html, {
  bool reduceMotion = false,
}) async {
  final view = HtmlViewportController();
  late InteractionController page;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 100,
            child: HtmlView(
              document: _document(html),
              controller: view,
              onInteraction: (controller) => page = controller,
            ),
          ),
        ),
      ),
    ),
  );
  return (view: view, page: page);
}

void main() {
  const tall = '<div style="height:1000px">text</div>';

  testWidgets('Space glides down most of a view, Shift+Space back up', (
    tester,
  ) async {
    final (:view, page: _) = await _show(tester, tall);
    await tester.tapAt(const Offset(150, 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(view.scrollY, greaterThan(0));
    expect(view.scrollY, lessThan(87.5));
    await tester.pumpAndSettle();
    expect(view.scrollY, 87.5);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(view.scrollY, 0);
  });

  testWidgets('End and Home go to the ends; a held arrow keeps going', (
    tester,
  ) async {
    final (:view, page: _) = await _show(tester, tall);
    await tester.tapAt(const Offset(150, 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(view.scrollY, view.maxScroll);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(view.scrollY, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(view.scrollY, 80);
  });

  testWidgets('keys scroll the box that was clicked, then the page', (
    tester,
  ) async {
    final (:view, :page) = await _show(
      tester,
      '<div id="box" style="height:60px;overflow:auto">'
      '<div style="height:100px">inside</div></div>$tall',
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final box = page.scrollerMetrics(page.document.byId('box'));
    expect(box.scroll.dy, 40);
    expect(view.scrollY, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(page.scrollerMetrics(page.document.byId('box')).scroll.dy, 40);
    expect(view.scrollY, 87.5);
  });

  testWidgets('Home and End go to the top and bottom of a box scrolling up', (
    tester,
  ) async {
    // Lines of vertical-rl rtl text run up: the box scrolls from 0 at the
    // bottom to -40 at the top, and Chrome's keys are physical (probe
    // t994).
    final (view: _, :page) = await _show(
      tester,
      '<div id="box" style="width:100px;height:60px;overflow:auto;'
      'writing-mode:vertical-rl;direction:rtl">'
      '<div style="width:200px;height:100px"></div></div>$tall',
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    final box = page.document.byId('box');
    expect(page.scrollerMetrics(box).scroll.dy, -40);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(page.scrollerMetrics(box).scroll.dy, 0);
  });

  testWidgets('with reduced motion keys jump', (tester) async {
    final (:view, page: _) = await _show(tester, tall, reduceMotion: true);
    await tester.tapAt(const Offset(150, 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(view.scrollY, 87.5);
  });

  testWidgets('a click stops a glide where it is', (tester) async {
    final (:view, page: _) = await _show(tester, tall);
    await tester.tapAt(const Offset(150, 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tapAt(const Offset(150, 50));
    final stopped = view.scrollY;
    await tester.pumpAndSettle();
    expect(view.scrollY, stopped);
    expect(stopped, lessThan(view.maxScroll));
  });
}
