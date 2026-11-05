import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

List<List<double>> _all(List<ui.Rect> rects) => [
  for (final rect in rects)
    [
      for (final value in [rect.left, rect.top, rect.width, rect.height])
        (value * 100).roundToDouble() / 100,
    ],
];

/// The edges of a box under `box-decoration-break: clone` stand on every
/// line a piece of it does; the text after a line start inside it is where
/// it is drawn, after the edge. Ahem glyphs are 10px at 10px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const html =
      '<p style="margin:0;width:60px;font:10px/20px Ahem">'
      '<span id="s" style="border:solid;border-width:0 4px;'
      'box-decoration-break:clone">xxx yyy</span></p>';

  test('the text of the second line stands after the start edge', () {
    final doc = layoutHtml(html);
    final text = doc.arena.firstChildIdx[doc.byId('s')];
    final rects = ClientRects(doc.layout);
    expect(_all(rects.textRects(text, 4, 7)), [
      [4, 25, 30, 10],
    ]);
    expect(_all(rects.textRects(text, 0, 3)), [
      [4, 5, 30, 10],
    ]);
  });

  test('each piece of the box holds both edges', () {
    final doc = layoutHtml(html);
    final rects = ClientRects(doc.layout).of(doc.byId('s'));
    expect(_all(rects), [
      [0, 5, 38, 10],
      [0, 25, 38, 10],
    ]);
  });
}
