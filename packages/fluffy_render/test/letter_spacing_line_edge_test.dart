import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

List<List<double>> _all(List<ui.Rect> rects) => [
  for (final rect in rects)
    [
      for (final value in [rect.left, rect.width])
        (value * 100).roundToDouble() / 100,
    ],
];

/// A letter-spaced line starts with its first glyph at the line's edge in
/// Chrome, the spacing after each glyph, also when the line is wider than
/// its box or justified (round 100, t1033 s / t1035 o..y, u / v). Ahem
/// 10px: each glyph 10px wide, 14px with 4px of spacing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(String style, String text, String width) {
    final doc = layoutHtml(
      '<div id="d" style="width:$width;font:10px/10px Ahem;$style">'
      '$text</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    return _all(ClientRects(doc.layout).textRects(node, 0, 100));
  }

  test('a line wider than its box starts at its edge', () {
    expect(rectsOf('letter-spacing:4px', 'aaaaaa', '40px'), [
      [0, 84],
    ]);
  });

  test('so does each line of a paragraph with a word too wide', () {
    expect(rectsOf('letter-spacing:4px', 'a aaaaaaaa', '40px'), [
      [0, 14],
      [0, 112],
    ]);
  });

  test('a justified line starts at its edge and ends at the other', () {
    expect(
      rectsOf(
        'letter-spacing:4px;text-align:justify',
        'a a a a a a a',
        '100px',
      ),
      [
        [0, 100],
        [0, 70],
      ],
    );
  });

  test('a justified paragraph of one line starts at its edge', () {
    expect(rectsOf('letter-spacing:4px;text-align:justify', 'a a', '100px'), [
      [0, 42],
    ]);
  });

  test('a last line text-align-last moves stands where it says', () {
    expect(rectsOf('letter-spacing:4px;text-align-last:right', 'aa', '100px'), [
      [72, 28],
    ]);
    expect(
      rectsOf('letter-spacing:4px;text-align-last:center', 'aa', '100px'),
      [
        [36, 28],
      ],
    );
  });
}
