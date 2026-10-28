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

/// Ahem glyphs are one em wide, so at 10px each character is 10px wide.
/// Chrome adds word spacing to every space and no-break space, once (checked
/// with tool/line_probe.sh, pages wordspacing and wordspacing2).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String box(String style, String text, {String width = '400px'}) =>
      '<div id="d" style="width:$width;font:10px/10px Ahem;$style">$text</div>';

  List<List<double>> rectsOf(String html) {
    final doc = layoutHtml(html);
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    return _all(ClientRects(doc.layout).textRects(text, 0, 100));
  }

  test('each space is as wide as the room says more', () {
    expect(rectsOf(box('word-spacing:5px', 'aa bb cc')), [
      [0, 0, 90, 10],
    ]);
    expect(rectsOf(box('word-spacing:-3px', 'aa bb cc')), [
      [0, 0, 74, 10],
    ]);
  });

  test('normal adds none', () {
    expect(rectsOf(box('word-spacing:normal', 'aa bb cc')), [
      [0, 0, 80, 10],
    ]);
  });

  test('a percentage is taken of the font size', () {
    expect(rectsOf(box('word-spacing:50%', 'aa bb cc')), [
      [0, 0, 90, 10],
    ]);
  });

  test('a no-break space gets the room too', () {
    expect(rectsOf(box('word-spacing:5px', 'aa bb  cc')), [
      [0, 0, 105, 10],
    ]);
  });

  test('a space that ends a style, or starts one, gets it', () {
    final doc = layoutHtml(
      box('word-spacing:5px', 'aa <b id="b">bb</b> <i id="i"> cc</i>'),
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('b'))), [
      [35, 0, 20, 10],
    ]);
    expect(_all(rects.of(doc.byId('i'))), [
      [70, 0, 20, 10],
    ]);
  });

  test('a space in a style of its own takes its own room', () {
    final doc = layoutHtml(
      box(
        'word-spacing:5px',
        'aa<span id="s" style="word-spacing:20px"> </span>bb',
      ),
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('s'))), [
      [20, 0, 30, 10],
    ]);
  });

  test('the room counts in where a line breaks', () {
    final plain = layoutHtml(box('', 'aa bb cc', width: '85px'));
    expect(plain.boxOf('d').height, 10);
    final spaced = layoutHtml(
      box('word-spacing:5px', 'aa bb cc', width: '85px'),
    );
    expect(spaced.boxOf('d').height, 20);
  });

  test('it is not added again to the width a box takes in a line', () {
    final doc = layoutHtml(
      '<div style="font:10px/10px Ahem;word-spacing:5px">'
      '<span id="s" style="display:inline-block">aa bb</span></div>',
    );
    expect(doc.boxOf('s').width, 55);
  });

  test('other white space gets none', () {
    expect(rectsOf(box('word-spacing:5px', 'aa bb')), [
      [0, 0, 50, 10],
    ]);
  });
}
