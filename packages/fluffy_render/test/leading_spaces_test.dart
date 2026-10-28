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

/// The spaces a line of `pre-wrap` or `break-spaces` text starts with are a
/// box of their own, as Chrome lists them (checked with tool/line_probe.sh,
/// pages letterspacing and prewrap). Ahem glyphs are 10px at 10px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(String style, String text) {
    final doc = layoutHtml(
      '<div id="d" style="width:400px;font:10px/10px Ahem;$style">$text</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    return _all(ClientRects(doc.layout).textRects(node, 0, 100));
  }

  for (final whiteSpace in ['pre-wrap', 'break-spaces']) {
    group(whiteSpace, () {
      test('the spaces at the start are a box and the word another', () {
        expect(rectsOf('white-space:$whiteSpace', '  ab'), [
          [0, 0, 20, 10],
          [20, 0, 20, 10],
        ]);
      });

      test('so are those at the start of a line after a break', () {
        expect(rectsOf('white-space:$whiteSpace', 'a\n  b'), [
          [0, 0, 10, 10],
          [10, 0, 0, 10],
          [0, 10, 20, 10],
          [20, 10, 10, 10],
        ]);
      });

      test('spaces between words are not', () {
        expect(rectsOf('white-space:$whiteSpace', 'a  b'), [
          [0, 0, 40, 10],
        ]);
      });
    });
  }

  test('pre keeps them in the box of the line', () {
    expect(rectsOf('white-space:pre', '  ab'), [
      [0, 0, 40, 10],
    ]);
  });

  test('letter spacing is not taken by what lets break-spaces text wrap', () {
    expect(rectsOf('white-space:break-spaces;letter-spacing:4px', 'a  b'), [
      [0, 0, 56, 10],
    ]);
  });

  test('the spaces at the start take their letter spacing', () {
    expect(rectsOf('white-space:break-spaces;letter-spacing:4px', '  b'), [
      [0, 0, 28, 10],
      [28, 0, 14, 10],
    ]);
  });
}
