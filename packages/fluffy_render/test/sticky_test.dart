import 'dart:ui' as ui;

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

  test('it stops at the padding of its parent, not its border box', () {
    // A box sticking to the bottom taller than the view would move up; it
    // may not leave its parent's content box, so it stays where it is.
    final doc = layoutHtml(
      '<div style="padding-top:12px"><div id="s" style="position:sticky;'
      'bottom:0;height:500px"></div></div>',
      width: 200,
      height: 100,
    );
    final rect = ClientRects(doc.layout).of(doc.byId('s')).single;
    expect(rect.top, 12);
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

  group('in a box that scrolls its own content', () {
    const boxed =
        '<div style="height:40px"></div>'
        '<div id="side" style="height:100px;overflow:auto">'
        '<div id="head" style="position:sticky;top:0;height:20px;'
        'background:#ff0000"></div>'
        '<div style="height:400px"></div></div>'
        '<div style="height:600px"></div>';

    test('it sticks to that box, not to the page', () async {
      final doc = layoutHtml(boxed, width: 200, height: 100);
      // The page scrolled past the box's top: the header stays at the top
      // of its box, which went up with the page.
      final paged = await renderPixels(
        doc,
        width: 200,
        height: 100,
        scrollY: 20,
      );
      expect(paged.at(10, 25), 0xFFFF0000);
      expect(paged.at(10, 5), 0xFFFFFFFF);
      // The box scrolled: the header stays at its top.
      doc.layout.setScroll(doc.byId('side'), 0, 150);
      final scrolled = await renderPixels(doc, width: 200, height: 100);
      expect(scrolled.at(10, 45), 0xFFFF0000);
      expect(scrolled.at(10, 70), 0xFFFFFFFF);
      final controller = InteractionController(doc);
      expect(controller.hitTest(10, 45, 0), doc.byId('head'));
      final rect = ClientRects(doc.layout).of(doc.byId('head')).first;
      expect(rect.top, 40);
    });

    test('a page whose sticky boxes all stick in boxes of their own is '
        'recorded once for any scroll offset', () {
      final doc = layoutHtml(boxed, width: 200, height: 100);
      final painter = HtmlPainter(doc, showScrollbars: false);
      final recorder = ui.PictureRecorder();
      painter.paintPage(
        ui.Canvas(recorder),
        const ui.Rect.fromLTWH(0, 0, 200, 300),
      );
      recorder.endRecording().dispose();
      expect(painter.pageIsScrollFree, isTrue);
    });
  });
}
