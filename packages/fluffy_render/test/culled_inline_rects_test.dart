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
/// Chrome culls an inline box with nothing of a box to show and lists the
/// rects of what it holds for it (checked with tool/line_probe.sh, pages
/// culled and culled2).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(String content, {String id = 'b'}) {
    final doc = layoutHtml(
      '<div style="width:400px;font:10px/10px Ahem">aa $content cc</div>',
    );
    return _all(ClientRects(doc.layout).of(doc.byId(id)));
  }

  test('text around an absolutely positioned box is two rects', () {
    expect(
      rectsOf(
        '<b id="b">bb <span style="position:absolute">x</span>dd</b>',
      ),
      [
        [30, 0, 30, 10],
        [60, 0, 20, 10],
      ],
    );
  });

  test('a float in it takes no part', () {
    expect(
      rectsOf('<b id="b">bb <span style="float:left">x</span>dd</b>'),
      [
        [40, 0, 30, 10],
        [70, 0, 20, 10],
      ],
    );
  });

  test('a culled box inside lists its own text apart', () {
    expect(rectsOf('<b id="b">bb <i>x</i>dd</b>'), [
      [30, 0, 30, 10],
      [60, 0, 10, 10],
      [70, 0, 20, 10],
    ]);
  });

  test('a box with padding inside is listed as its border box', () {
    expect(rectsOf('<b id="b">bb <i style="padding:0 2px">x</i>dd</b>'), [
      [30, 0, 30, 10],
      [60, 0, 14, 10],
      [74, 0, 20, 10],
    ]);
  });

  test('an atomic box inside keeps one rect a line', () {
    expect(
      rectsOf(
        '<b id="b">bb <span style="display:inline-block;width:10px;'
        'height:10px"></span>dd</b>',
      ),
      [
        [30, 2, 60, 10],
      ],
    );
  });

  test('a box with a background is not culled', () {
    expect(
      rectsOf(
        '<b id="b" style="background:red">bb '
        '<span style="position:absolute">x</span>dd</b>',
      ),
      [
        [30, 0, 50, 10],
      ],
    );
  });
}
