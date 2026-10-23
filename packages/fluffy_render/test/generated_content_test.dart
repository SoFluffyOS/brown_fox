import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Rect box(FluffyDocument doc, String id) =>
    doc.layout.borderBoxInDocument(doc.byId(id));

void main() {
  test('::before text takes inline space before the content', () {
    final doc = layoutHtml(
      '<p id="p">cd</p>',
      css: 'p { margin: 0 } p::before { content: "ab" }',
    );
    expect(box(doc, 'p').width, 400);
    final run = doc.layout.store.runs[doc.byId('p')]!.first;
    final paragraph = doc.layout.inline.paragraphFor(run);
    expect(paragraph.longestLine, closeTo(40, 0.01));
  });

  test('an empty block ::after clears floats like a clearfix', () {
    final doc = layoutHtml(
      '<div id="box"><div style="float:left;width:10px;height:50px"></div></div>',
      css: '#box::after { content: ""; display: block; clear: both }',
    );
    expect(box(doc, 'box').height, 50);
  });

  test('a block ::before with a size is a box of its own', () {
    final doc = layoutHtml(
      '<div id="d">x</div>',
      css:
          '#d::before { content: ""; display: block; width: 30px; height: 12px }',
    );
    final d = box(doc, 'd');
    expect(d.height, 22);
  });

  test('an absolutely positioned ::after is placed against its element', () {
    final doc = layoutHtml(
      '<div id="d" style="position:relative;width:100px;height:40px"></div>',
      css:
          '#d::after { content: ""; position: absolute; right: 0; top: 0; width: 10px; height: 10px; background: red }',
    );
    final after = doc.arena.pseudoOf(doc.byId('d'), before: false);
    expect(after, isNot(-1));
    final rect = doc.layout.borderBoxInDocument(after);
    expect(rect.left, 90);
    expect(rect.top, 0);
  });

  test('hitting a generated box reports its element', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"></div>',
      css:
          '#d::before { content: ""; display: block; width: 100px; height: 20px }',
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(10, 10, 0), doc.byId('d'));
  });
}
