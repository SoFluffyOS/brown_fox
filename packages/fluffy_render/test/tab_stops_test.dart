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

/// Ahem glyphs are one em wide, so at 10px each character is 10px wide and a
/// tab stop of eight spaces is 80px. Chrome measures a tab from the start of
/// its line to the next multiple of the tab size, lists a run of tabs as one
/// fragment, and gives a tab at least half a space (checked with
/// tool/line_probe.sh, page tabs).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(String style, String text, {int to = 100}) {
    final doc = layoutHtml(
      '<div id="d" style="width:400px;font:10px/10px Ahem;$style">$text</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    return _all(ClientRects(doc.layout).textRects(node, 0, to));
  }

  test('a tab goes on to the next multiple of eight spaces', () {
    expect(rectsOf('white-space:pre', 'ab\tc'), [
      [0, 0, 20, 10],
      [20, 0, 60, 10],
      [80, 0, 10, 10],
    ]);
  });

  test('a tab at the start of a line is a whole stop', () {
    expect(rectsOf('white-space:pre', '\ta'), [
      [0, 0, 80, 10],
      [80, 0, 10, 10],
    ]);
  });

  test('a run of tabs is one fragment of as many stops', () {
    expect(rectsOf('white-space:pre', 'a\t\tb'), [
      [0, 0, 10, 10],
      [10, 0, 150, 10],
      [160, 0, 10, 10],
    ]);
  });

  test('a stop is counted from the start of each line', () {
    expect(rectsOf('white-space:pre', 'abc\ndef\tg'), [
      [0, 0, 30, 10],
      [30, 0, 0, 10],
      [0, 10, 30, 10],
      [30, 10, 50, 10],
      [80, 10, 10, 10],
    ]);
  });

  test('tab-size is a number of spaces or a length', () {
    expect(rectsOf('white-space:pre;tab-size:4', 'ab\tc'), [
      [0, 0, 20, 10],
      [20, 0, 20, 10],
      [40, 0, 10, 10],
    ]);
    expect(rectsOf('white-space:pre;tab-size:35px', 'ab\tc'), [
      [0, 0, 20, 10],
      [20, 0, 15, 10],
      [35, 0, 10, 10],
    ]);
  });

  test('a stop counts what the line holds before it, in any font', () {
    final doc = layoutHtml(
      '<div id="d" style="width:400px;font:10px/10px Ahem;white-space:pre">'
      'a<span style="font-size:20px">b</span>\tc</div>',
    );
    final tab =
        doc.arena.nextSiblingIdx[doc.arena.firstChildIdx[doc.byId('d')]];
    final after = doc.arena.nextSiblingIdx[tab];
    expect(_all(ClientRects(doc.layout).textRects(after, 0, 2)), [
      [30, 3, 50, 10],
      [80, 3, 10, 10],
    ]);
  });

  test('a tab takes at least half a space', () {
    // A stop of 24px: two characters leave 4px, less than half of 10.
    expect(rectsOf('white-space:pre;tab-size:2.4', 'ab\tc'), [
      [0, 0, 20, 10],
      [20, 0, 28, 10],
      [48, 0, 10, 10],
    ]);
  });

  test('pre-wrap and break-spaces set tabs as pre does', () {
    for (final space in ['pre-wrap', 'break-spaces']) {
      expect(rectsOf('white-space:$space', 'ab\tc'), [
        [0, 0, 20, 10],
        [20, 0, 60, 10],
        [80, 0, 10, 10],
      ], reason: space);
    }
  });

  test('offsets into the text count a tab as one character', () {
    expect(rectsOf('white-space:pre', 'ab\tcd', to: 100).length, 3);
    final doc = layoutHtml(
      '<div id="d" style="width:400px;font:10px/10px Ahem;white-space:pre">'
      'ab\tcd</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout);
    expect(_all(rects.textRects(node, 3, 4)), [
      [80, 0, 10, 10],
    ]);
    expect(_all(rects.textRects(node, 2, 3)), [
      [20, 0, 60, 10],
    ]);
  });

  test('other white space does not make stops', () {
    expect(rectsOf('white-space:pre-line', 'ab\tc'), [
      [0, 0, 40, 10],
    ]);
  });
}
