import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The first line keeps its first box or word after a `text-indent` when it
/// does not fit the room left, as Chrome lets it overflow, instead of a line
/// holding only the indent (probes t916 n, t918 m/n/p). Ahem letters are 10px
/// wide on 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(FluffyDocument doc, String id) => [
    for (final ui.Rect rect in ClientRects(doc.layout).of(doc.byId(id)))
      [
        for (final value in [rect.left, rect.top, rect.width])
          (value * 100).roundToDouble() / 100,
      ],
  ];

  test('an inline-block after a text-indent stays on the first line', () {
    final laid = layoutHtml(
      '<div id="d" style="width:150px;font:10px/10px Ahem;text-indent:30px">'
      '<span id="b" style="display:inline-block;width:130px;height:10px">'
      '</span> <span id="t">XX XX XX XX XX XX XX</span></div>',
    );
    final b = laid.boxOf('b');
    expect((b.x, b.y), (30, 0));
    expect(rectsOf(laid, 't').map((rect) => rect.first), [0, 0]);
    expect(laid.boxOf('d').height, lessThan(40));
  });

  test('a full-width image after a text-indent stays on the first line', () {
    final laid = layoutHtml(
      '<div id="d" style="width:150px;font:10px/10px Ahem;text-indent:20px">'
      '<img id="i" style="width:100%;height:20px"></div>',
    );
    final i = laid.boxOf('i');
    expect((i.x, i.y), (20, 0));
    expect(laid.boxOf('d').height, lessThan(30));
  });

  test('an inside list marker is content a line ends after', () {
    final laid = layoutHtml(
      '<ul style="list-style-position:inside;padding:0;width:150px;'
      'font:10px/10px Ahem"><li><img id="i" style="width:140px;height:10px">'
      '</li></ul>',
    );
    final i = laid.boxOf('i');
    expect(i.x, 0);
  });

  test('a word that fits the line but not the indented room stays', () {
    final laid = layoutHtml(
      '<div id="d" style="width:150px;font:10px/10px Ahem;text-indent:40px">'
      '<span id="w">XXXXXXXXXXXX</span> <span id="r">XXXXXXX XXXXXXXX</span>'
      '</div>',
    );
    expect(rectsOf(laid, 'w'), [
      [40, 0, 120],
    ]);
    expect(rectsOf(laid, 'r'), [
      [0, 10, 70],
      [0, 20, 80],
    ]);
    expect(laid.boxOf('d').height, 30);
    // Built again after the pool let go of it, the paragraph breaks the same.
    laid.layout.paragraphs.clear();
    expect(rectsOf(laid, 'w'), [
      [40, 0, 120],
    ]);
    expect(rectsOf(laid, 'r'), [
      [0, 10, 70],
      [0, 20, 80],
    ]);
  });
}
