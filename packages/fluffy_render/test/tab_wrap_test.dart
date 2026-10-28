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

/// Ahem glyphs are one em wide, so at 10px a character is 10px and a tab
/// stop, eight spaces, 80px. A tab that does not fit where lines wrap stays
/// at the end of its line, as Chrome keeps it, and the text after it goes to
/// the next line (checked with tool/line_probe.sh, page tabs).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(String whiteSpace, String text) {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;font:10px/10px Ahem;'
      'white-space:$whiteSpace">$text</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    return _all(ClientRects(doc.layout).textRects(node, 0, 100));
  }

  for (final whiteSpace in ['pre-wrap', 'break-spaces']) {
    group(whiteSpace, () {
      test('a tab that does not fit hangs and the text goes on', () {
        expect(rectsOf(whiteSpace, 'aaaaaaaaa\tb'), [
          [0, 0, 90, 10],
          [90, 0, 70, 10],
          [0, 10, 10, 10],
        ]);
      });

      test('tabs at the end of a line hang together, or one breaks off', () {
        final hangs = whiteSpace == 'pre-wrap';
        expect(rectsOf(whiteSpace, 'aaaaaaaaa\t\tb'), switch (hangs) {
          true => [
            [0, 0, 90, 10],
            [90, 0, 150, 10],
            [0, 10, 10, 10],
          ],
          false => [
            [0, 0, 90, 10],
            [90, 0, 70, 10],
            [0, 10, 80, 10],
            [80, 10, 10, 10],
          ],
        });
      });

      test('a tab that fits is where it was', () {
        expect(rectsOf(whiteSpace, 'aa\tb'), [
          [0, 0, 20, 10],
          [20, 0, 60, 10],
          [80, 0, 10, 10],
        ]);
      });
    });
  }
}
