import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/src/layout/bidi_line_order.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide, so at 10px each letter is 10px wide. Boxes
/// in a line are ordered with the text around them by the bidirectional
/// algorithm, as Chrome orders them; the text engine sets them as if they
/// read from the left.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 'font:10px/10px Ahem';
  String box(String id, int width) =>
      '<i id="$id" style="display:inline-block;width:${width}px;height:6px;'
      'background:#f00"></i>';

  LaidParagraph paragraphOf(FluffyDocument doc, String id) =>
      doc.layout.inline.paragraphFor(
            doc.layout.store.runs[doc.byId(id)]!.first,
          )
          as LaidParagraph;

  test('boxes in a line that reads from the right stand from the right, '
      'between the words they come between', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:200px;$font">'
      'אב ${box('a', 30)} גד ${box('b', 50)}</div>',
    );
    expect(doc.boxOf('a').x, closeTo(140, 0.01));
    expect(doc.boxOf('b').x, closeTo(50, 0.01));
  });

  test('a line of boxes alone that reads from the right starts at the '
      'right with the first', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:200px;$font">'
      '${box('a', 30)} ${box('b', 50)}</div>',
    );
    expect(doc.boxOf('a').x, closeTo(170, 0.01));
    expect(doc.boxOf('b').x, closeTo(110, 0.01));
  });

  test('a box between words that read from the right in a line that reads '
      'from the left is reversed with them', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;$font">'
      'ab אבג ${box('a', 30)} דה cd</div>',
    );
    expect(doc.boxOf('a').x, closeTo(60, 0.01));
  });

  test('the text of a raised inline element is read with the text around '
      'it: a reference after a word that reads from the left goes with it', () {
    // "ab[1]": the number follows "ab", so it and its brackets read from
    // the left with it, as Chrome reads them; a box standing for the
    // element read as a neutral would go to the left of "ab".
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:300px;$font">'
      'אב ab<span id="s" style="vertical-align:4px">[1]</span> גד</div>',
    );
    expect(doc.rect('s')[0], closeTo(240, 0.01));
  });

  test('an isolated raised element reads as a neutral in the text around '
      'it', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:300px;$font">'
      'אב ab<span id="s" style="vertical-align:4px;unicode-bidi:isolate">'
      '[1]</span> גד</div>',
    );
    expect(doc.rect('s')[0], closeTo(220, 0.01));
  });

  test('a box overridden to read from the right is reversed with the text '
      'of the override', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;$font"><bdo dir="rtl">'
      'abc ${box('a', 30)} ${box('b', 50)} def</bdo></div>',
    );
    expect(doc.boxOf('b').x, closeTo(40, 0.01));
    expect(doc.boxOf('a').x, closeTo(100, 0.01));
  });

  test('the text a box moves is measured, hit and drawn where it stands', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:200px;$font">'
      'אב ${box('a', 30)} גד ${box('b', 50)}</div>',
    );
    final paragraph = paragraphOf(doc, 'd');
    final words = paragraph.getBoxesForRange(5, 7);
    final lefts = [for (final word in words) word.left]..sort();
    final rights = [for (final word in words) word.right]..sort();
    expect(lefts.first, closeTo(110, 0.01));
    expect(rights.last, closeTo(130, 0.01));
    final hit = paragraph.getPositionForOffset(const ui.Offset(125, 5));
    expect(hit.offset, inInclusiveRange(5, 6));
  });

  test(
    'the glyphs of the text a box moves are drawn where it stands',
    () async {
      final doc = layoutHtml(
        '<div id="d" dir="rtl" style="width:200px;$font;color:#000">'
        'אב ${box('a', 30)} גד ${box('b', 50)}</div>',
      );
      final pixels = await renderPixels(doc, width: 200, height: 20);
      // The second word, after the box that stands right of it.
      expect(pixels.at(145, 5), 0xFFFF0000);
      expect(pixels.at(75, 5), 0xFFFF0000);
      // The second word, between the boxes, and no box over it.
      expect(pixels.inkIn(111, 0, 129, 10), greaterThan(20));
      var red = 0;
      for (var x = 111; x < 129; x++) {
        if (pixels.at(x, 5) == 0xFFFF0000) red++;
      }
      expect(red, 0);
    },
  );

  test('a paragraph that reads from the left with nothing that reads from '
      'the right is never ordered again', () {
    final doc = layoutHtml(
      '<div id="d" style="width:200px;$font">ab ${box('a', 30)} cd</div>',
    );
    expect(paragraphOf(doc, 'd').script.mayMisorderBoxes, isFalse);
    expect(doc.boxOf('a').x, closeTo(30, 0.01));
  });

  test('a line holding the edge of a box or a tab keeps the order the text '
      'engine gives it', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:300px;$font;white-space:pre">'
      'ab\t${box('a', 30)} \u05D0\u05D1</div>',
    );
    final paragraph = paragraphOf(doc, 'd');
    expect(paragraph.script.edgeSpacers, isNotEmpty);
    expect(BidiLineOrder.of(paragraph.script, paragraph.native), isNull);
  });

  test('the boxes of an isolated inline box with an edge stand from the '
      'right in a line that reads from the right, its edge on the side it '
      'starts', () {
    // The edit links of a Wikipedia heading that reads from the right.
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:300px;$font">\u05D0\u05D1'
      '<span id="s" style="unicode-bidi:isolate;margin-inline-start:20px">'
      '${box('a', 30)}${box('b', 50)}</span></div>',
    );
    expect(doc.boxOf('a').x, closeTo(230, 0.01));
    expect(doc.boxOf('b').x, closeTo(180, 0.01));
    final span = ClientRects(doc.layout).of(doc.byId('s')).single;
    expect(span.left, closeTo(180, 0.01));
    expect(span.width, closeTo(80, 0.01));
  });

  test('a box that reads from the left in a line that reads from the right '
      'keeps its left edge on the left and its boxes in order', () {
    final doc = layoutHtml(
      '<div id="d" dir="rtl" style="width:300px;$font">'
      '<span id="s" dir="ltr" style="padding:0 15px 0 5px">'
      '${box('a', 30)}${box('b', 20)}</span> \u05D0\u05D1</div>',
    );
    expect(doc.boxOf('a').x, closeTo(235, 0.01));
    expect(doc.boxOf('b').x, closeTo(265, 0.01));
    final span = ClientRects(doc.layout).of(doc.byId('s')).single;
    expect(span.left, closeTo(230, 0.01));
    expect(span.width, closeTo(70, 0.01));
  });
}
