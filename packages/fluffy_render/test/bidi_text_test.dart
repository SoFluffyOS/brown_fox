import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide, so at 10px each letter is 10px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const box = 'width:100px;font:10px/10px Ahem';

  List<List<double>> textRects(FluffyDocument doc, String id) {
    final text = doc.layout.arena.firstChildIdx[doc.byId(id)];
    final length = doc.layout.arena.textOf(text).length;
    return [
      for (final rect in ClientRects(doc.layout).textRects(text, 0, length))
        [
          (rect.left * 10).roundToDouble() / 10,
          (rect.width * 10).roundToDouble() / 10,
        ],
    ];
  }

  ui.Paragraph paragraphOf(FluffyDocument doc, String id) {
    final run = doc.layout.store.runs[doc.byId(id)]!.first;
    return doc.layout.inline.paragraphFor(run);
  }

  test('a block that reads from the right sets its text against the right '
      'edge', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="$box">aaaa bbbb</div>',
    );
    expect(textRects(doc, 'd'), [
      [10, 90],
    ]);
  });

  test('punctuation that ends the text stands left of it in a line that '
      'reads from the right', () {
    final doc = layoutHtml('<div id="d" dir="rtl" style="$box">aaaa!</div>');
    expect(textRects(doc, 'd'), [
      [50, 10],
      [60, 40],
    ]);
    final ltr = layoutHtml('<div id="d" style="$box">aaaa!</div>');
    expect(textRects(ltr, 'd'), [
      [0, 50],
    ]);
  });

  test('text of the other direction is a box of its own on the line', () {
    final doc = layoutHtml(
      '<div id="d" style="$box">aa אבג bb</div>',
    );
    expect(textRects(doc, 'd').length, greaterThan(1));
  });

  test('the space that hangs at the end of a line that reads from the right '
      'is no box of its own', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:130px;font:10px/10px Ahem">'
      'אבגד הוזח abc טיכל</div>',
    );
    // The Hebrew and the Latin of the first line, and the second line.
    expect(textRects(doc, 'd').length, 3);
  });

  test('dir="auto" reads from the right when the text starts that way', () {
    final doc = layoutHtml(
      '<div id="d" dir="auto" style="$box">אב aaaa</div>',
    );
    final boxes = paragraphOf(doc, 'd').getBoxesForRange(0, 2);
    expect(boxes.first.direction, ui.TextDirection.rtl);
    final latin = layoutHtml('<div id="d" dir="auto" style="$box">aa</div>');
    expect(textRects(latin, 'd'), [
      [0, 20],
    ]);
  });

  test(
    'bdo reverses the order of what it holds, an isolate keeps it apart',
    () {
      final doc = layoutHtml(
        '<div id="d" style="$box">aaa <bdo id="o" dir="rtl">abc def</bdo> zzz'
        '</div>',
      );
      final inside = paragraphOf(doc, 'd').getBoxesForRange(5, 11);
      expect(
        inside.map((box) => box.direction),
        everyElement(ui.TextDirection.rtl),
      );
      final plain = layoutHtml(
        '<div id="d" style="$box">aaa <span id="o">abc def</span> zzz</div>',
      );
      final outside = paragraphOf(plain, 'd').getBoxesForRange(4, 11);
      expect(
        outside.map((box) => box.direction),
        everyElement(ui.TextDirection.ltr),
      );
    },
  );

  test('a bdi sets its text where it falls in the line, its own direction '
      'kept inside', () {
    final doc = layoutHtml(
      '<div id="d" style="width:200px;font:10px/10px Ahem">aa '
      '<bdi id="i">\u05D0\u05D1 bb</bdi> cc</div>',
    );
    final boxes = paragraphOf(doc, 'd').getBoxesForRange(3, 9);
    expect(boxes.map((box) => box.direction), contains(ui.TextDirection.rtl));
    expect(boxes.map((box) => box.direction), contains(ui.TextDirection.ltr));
    expect(textRects(doc, 'i').length, 2);
  });
}
