import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const html =
      '<div style="height:50px"></div>'
      '<div id="wrap" style="height:400px">'
      '<div id="bar" style="position:sticky;top:10px;height:20px;background:#ff0000"></div>'
      '</div><div style="height:300px"></div>';

  test('a sticky box stays put while the page is above it', () async {
    final doc = layoutHtml(html, width: 200, height: 100);
    final px = await renderPixels(doc, width: 200, height: 100);
    expect(px.at(10, 60), 0xFFFF0000);
    expect(px.at(10, 25), 0xFFFFFFFF);
  });

  test('it sticks at its top inset once scrolled past', () async {
    final doc = layoutHtml(html, width: 200, height: 100);
    final px = await renderPixels(doc, width: 200, height: 100, scrollY: 150);
    expect(px.at(10, 15), 0xFFFF0000);
    expect(px.at(10, 50), 0xFFFFFFFF);
  });

  test('it stops at the bottom of its parent', () async {
    final doc = layoutHtml(html, width: 200, height: 100);
    // The parent ends at 450, so at scroll 430 the bar can only sit at
    // 430..450, not at its inset of 440..460.
    final px = await renderPixels(doc, width: 200, height: 100, scrollY: 430);
    expect(px.at(10, 10), 0xFFFF0000);
    expect(px.at(10, 25), 0xFFFFFFFF);
  });

  test('hits follow the stuck box', () {
    final doc = layoutHtml(html, width: 200, height: 100);
    final controller = InteractionController(doc);
    expect(controller.hitTest(10, 15, 150), doc.byId('bar'));
    expect(controller.hitTest(10, 60, 150), isNot(doc.byId('bar')));
  });

  test('sticky does not shift the box in layout', () {
    final doc = layoutHtml(html, width: 200, height: 100);
    expect(doc.layout.borderBoxInDocument(doc.byId('bar')).top, 50);
  });
}
