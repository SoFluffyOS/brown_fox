import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const html =
      '<div id="box" style="width:100px;height:50px;overflow:auto">'
      '<div id="tall" style="height:200px;background:#ff0000"></div></div>'
      '<div id="after" style="height:10px"></div>';

  test('a scroll container reports how far it can scroll', () {
    final doc = layoutHtml(html, width: 200, height: 100);
    final range = doc.layout.maxScroll(doc.byId('box'));
    expect(range.dy, 150);
    expect(range.dx, 0);
  });

  test('a border alone does not make a box scrollable', () {
    final doc = layoutHtml(
      '<pre id="box" style="margin:0;border:2px solid red;overflow:auto">hi</pre>',
      width: 200,
      height: 100,
    );
    final range = doc.layout.maxScroll(doc.byId('box'));
    expect(range.dx, 0);
    expect(range.dy, 0);
  });

  test('scrolling clamps to the content', () {
    final doc = layoutHtml(html, width: 200, height: 100);
    final box = doc.byId('box');
    expect(doc.layout.setScroll(box, 0, 80), isTrue);
    expect(doc.layout.scrollOf(box).dy, 80);
    doc.layout.setScroll(box, 0, 9999);
    expect(doc.layout.scrollOf(box).dy, 150);
    expect(doc.layout.setScroll(box, 0, 9999), isFalse);
    doc.layout.setScroll(box, 0, -10);
    expect(doc.layout.scrollOf(box).dy, 0);
  });

  test('a scrolled box paints its content shifted and clipped', () async {
    final doc = layoutHtml(
      '<div id="box" style="width:100px;height:50px;overflow:auto">'
      '<div style="height:40px;background:#ff0000"></div>'
      '<div style="height:40px;background:#00ff00"></div>'
      '<div style="height:40px;background:#0000ff"></div></div>',
      width: 200,
      height: 100,
    );
    final before = await renderPixels(doc, width: 200, height: 100);
    expect(before.at(20, 10), 0xFFFF0000);
    doc.layout.setScroll(doc.byId('box'), 0, 40);
    final after = await renderPixels(doc, width: 200, height: 100);
    expect(after.at(20, 10), 0xFF00FF00);
    expect(after.at(20, 45), 0xFF0000FF);
    expect(after.at(20, 70), 0xFFFFFFFF);
  });

  test('the wheel scrolls the box under the pointer before the page', () {
    final doc = layoutHtml(html, width: 200, height: 100);
    final controller = InteractionController(doc);
    expect(controller.wheel(20, 20, 0, 0, 30), isTrue);
    expect(doc.layout.scrollOf(doc.byId('box')).dy, 30);
    doc.layout.setScroll(doc.byId('box'), 0, 150);
    expect(controller.wheel(20, 20, 0, 0, 30), isFalse);
    expect(controller.wheel(20, 80, 0, 0, 30), isFalse);
  });

  test('the wheel over a part of the page not laid out yet lays out '
      'nothing and leaves the scroll to the page', () {
    final rows = [
      for (var index = 0; index < 400; index++)
        '<p style="height:40px;margin:0">row $index</p>',
    ].join();
    final doc = FluffyDocument()
      ..loadString('<body style="margin:0">$rows</body>');
    doc.pump(200, 100, visibleBottom: 100);
    expect(doc.needsLayoutFor(5000), isTrue);
    final laidOut = doc.layoutMicros;
    final controller = InteractionController(doc);
    expect(controller.wheel(20, 20, 4900, 0, 30), isFalse);
    expect(doc.needsLayoutFor(5000), isTrue);
    expect(doc.layoutMicros, laidOut);
  });

  test('hits inside a scrolled box land on the scrolled content', () {
    final doc = layoutHtml(
      '<div id="box" style="width:100px;height:50px;overflow:auto">'
      '<div id="a" style="height:40px"></div><div id="b" style="height:40px"></div></div>',
      width: 200,
      height: 100,
    );
    final controller = InteractionController(doc);
    expect(controller.hitTest(10, 10, 0), doc.byId('a'));
    doc.layout.setScroll(doc.byId('box'), 0, 40);
    expect(controller.hitTest(10, 10, 0), doc.byId('b'));
  });

  test('overflow hidden clips but the wheel leaves it alone', () {
    final doc = layoutHtml(
      '<div id="box" style="width:100px;height:50px;overflow:hidden">'
      '<div style="height:200px"></div></div>',
      width: 200,
      height: 100,
    );
    final controller = InteractionController(doc);
    expect(controller.wheel(20, 20, 0, 0, 30), isFalse);
    expect(doc.layout.maxScroll(doc.byId('box')).dy, 150);
    expect(ui.Offset.zero, doc.layout.scrollOf(doc.byId('box')));
  });

  test('overlay scrollbars can be left out of a paint', () async {
    // The tall child is red; the scrollbar thumb is translucent black
    // over it, so a darker pixel near the right edge marks the thumb.
    Future<int> edge({required bool scrollbars}) async {
      final doc = layoutHtml(html, width: 200, height: 100);
      final pixels = await renderPixels(
        doc,
        width: 200,
        height: 100,
        showScrollbars: scrollbars,
      );
      return pixels.at(94, 10);
    }

    expect(await edge(scrollbars: false), 0xFFFF0000);
    expect(await edge(scrollbars: true), isNot(0xFFFF0000));
  });
}
