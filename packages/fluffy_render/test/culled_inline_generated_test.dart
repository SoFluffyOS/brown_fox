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

/// Chrome culls an inline box with nothing of a box to show whatever
/// `::before` and `::after` boxes it has, and lists their rects apart from
/// those of its own text, in order (probe t1063). Ahem glyphs are one em
/// wide: 10px a character.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(String css, String content) {
    final doc = layoutHtml(
      '<style>$css</style>'
      '<div style="width:400px;font:10px/10px Ahem">aa $content cc</div>',
    );
    return _all(ClientRects(doc.layout).of(doc.byId('b')));
  }

  test('generated text is listed apart from the text', () {
    expect(rectsOf('#b::before { content: "xx" }', '<b id="b">bb</b>'), [
      [30, 0, 20, 10],
      [50, 0, 20, 10],
    ]);
    expect(rectsOf('#b::after { content: "yy" }', '<b id="b">bb</b>'), [
      [30, 0, 20, 10],
      [50, 0, 20, 10],
    ]);
    expect(
      rectsOf(
        '#b::before { content: "x" } #b::after { content: "y" }',
        '<b id="b">bb <i>c</i></b>',
      ),
      [
        [30, 0, 10, 10],
        [40, 0, 30, 10],
        [70, 0, 10, 10],
        [80, 0, 10, 10],
      ],
    );
  });

  test('a generated box with padding is listed as its border box', () {
    expect(
      rectsOf(
        '#b::before { content: "x"; padding: 0 5px }',
        '<b id="b">bb</b>',
      ),
      [
        [30, 0, 20, 10],
        [50, 0, 20, 10],
      ],
    );
  });

  test('an atomic generated box keeps the box unculled', () {
    expect(
      rectsOf(
        '#b::before { content: "x"; display: inline-block }',
        '<b id="b">bb</b>',
      ),
      [
        [30, 0, 30, 10],
      ],
    );
  });
}
