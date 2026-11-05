import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where Chrome puts the edges of an inline box split over lines: the start
/// edge on the side the box starts on, the right for a box that reads from
/// the right, whichever way its text reads, counted first where lines
/// break; and the end of a box right after a space that ends a line on that
/// line, past its end if need be. The numbers are Chrome's for the same
/// pages in Ahem (checked with tool/line_probe.sh, pages rtlboxes, rows e12
/// to e14, and writing3, row s14).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const edges =
      'margin:0 4px 0 9px;padding:0 3px 0 6px;border:solid;'
      'border-width:0 2px 0 5px';

  /// The client rects of the element `s` in [html], from the top left of
  /// the element `d`.
  List<Rect> rectsOf(String html) {
    final doc = layoutHtml(html);
    final rects = ClientRects(doc.layout);
    final origin = rects.of(doc.byId('d')).first.topLeft;
    return [
      for (final rect in rects.of(doc.byId('s'))) rect.shift(-origin),
    ];
  }

  void expectRects(List<Rect> actual, List<List<double>> chrome) {
    expect(actual.length, chrome.length, reason: '$actual');
    for (var index = 0; index < chrome.length; index++) {
      final [x, y, w, h] = chrome[index];
      final rect = actual[index];
      final reason = 'rect $index: $rect';
      expect(rect.left, closeTo(x, 0.01), reason: reason);
      expect(rect.top, closeTo(y, 0.01), reason: reason);
      expect(rect.width, closeTo(w, 0.01), reason: reason);
      expect(rect.height, closeTo(h, 0.01), reason: reason);
    }
  }

  test('a box that reads from the right with text that reads from the left '
      'in a block that reads from the right', () {
    final rects = rectsOf(
      '<div id="d" style="width:150px;font:10px Ahem;direction:rtl">'
      'abc <b id="s" style="$edges">def ghi jkl mno pqr stu vwx</b> yz</div>',
    );
    expectRects(rects, [
      [71, 0, 75, 10],
      [0, 10, 150, 10],
      [79, 20, 41, 10],
    ]);
  });

  test('a box that reads from the right with text that reads from the left '
      'in a block that reads from the left', () {
    final rects = rectsOf(
      '<div id="d" style="width:150px;font:10px Ahem">'
      'abc <b id="s" style="$edges;direction:rtl">'
      'def ghi jkl mno pqr stu vwx</b> yz</div>',
    );
    expectRects(rects, [
      [40, 0, 75, 10],
      [0, 10, 150, 10],
      [9, 20, 41, 10],
    ]);
  });

  test('a box that reads from the left in a block that reads from the right '
      'starts on its left', () {
    final rects = rectsOf(
      '<div id="d" style="width:150px;font:10px Ahem;direction:rtl">'
      '<b id="s" style="$edges;direction:ltr">'
      'abc def ghi jkl mno pqr stu</b></div>',
    );
    expectRects(rects, [
      [29, 0, 121, 10],
      [40, 10, 110, 10],
      [111, 20, 35, 10],
    ]);
  });

  test('the end of a box after a space stays on the line of the space', () {
    final rects = rectsOf(
      '<div id="d" style="width:126px;font:10px Ahem">aaaaaaaa '
      '<span id="s" style="padding:0 3px;border:1px solid">bbb </span>'
      'cccc</div>',
    );
    expectRects(rects, [
      [90, -1, 38, 12],
    ]);
  });

  test('the word after it starts its line', () {
    final doc = layoutHtml(
      '<div id="d" style="width:126px;font:10px Ahem">aaaaaaaa '
      '<span id="s" style="padding:0 3px;border:1px solid">bbb </span>'
      'cccc</div>',
    );
    final rects = ClientRects(doc.layout);
    final origin = rects.of(doc.byId('d')).first.topLeft;
    final after = doc.arena.flatNextSibling(doc.byId('s'));
    final word = rects.textRects(after, 0, 4).single.shift(-origin);
    expect(word.left, closeTo(0, 0.01));
    expect(word.top, closeTo(10, 0.01));
  });

  test('the end of a box after a space stays before a box after it', () {
    final doc = layoutHtml(
      '<div id="d" style="width:126px;font:10px Ahem">aaaaaaaa '
      '<span id="s" style="padding:0 3px;border:1px solid">bbb </span>'
      '<span id="t" style="padding:0 3px;border:1px solid">cccc</span></div>',
    );
    final rects = ClientRects(doc.layout);
    final origin = rects.of(doc.byId('d')).first.topLeft;
    expectRects(
      [for (final rect in rects.of(doc.byId('s'))) rect.shift(-origin)],
      [
        [90, -1, 38, 12],
      ],
    );
    expectRects(
      [for (final rect in rects.of(doc.byId('t'))) rect.shift(-origin)],
      [
        [0, 9, 48, 12],
      ],
    );
  });

  test('the end of a box after a space at the end of its block counts', () {
    final rects = rectsOf(
      '<div id="d" style="width:126px;font:10px Ahem">aaaaaaaa '
      '<span id="s" style="padding:0 3px;border:1px solid">bbb </span></div>',
    );
    expectRects(rects, [
      [0, 9, 38, 12],
    ]);
  });

  test('the end of a box after a space before a break or a block counts', () {
    for (final after in ['<br>cccc', '<div>cccc</div>']) {
      final rects = rectsOf(
        '<div id="d" style="width:126px;font:10px Ahem">aaaaaaaa '
        '<span id="s" style="padding:0 3px;border:1px solid">bbb </span>'
        '$after</div>',
      );
      expectRects(rects, [
        [0, 9, 38, 12],
      ]);
    }
  });

  test('mid-line the end of a box after a space stays after it', () {
    final rects = rectsOf(
      '<div id="d" style="width:300px;font:10px Ahem">aaaaaaaa '
      '<span id="s" style="padding:0 3px;border:1px solid">bbb </span>'
      'cccc</div>',
    );
    expectRects(rects, [
      [90, -1, 48, 12],
    ]);
  });

  test('the end of an isolated box after a space at the end of its block '
      'drops the space', () {
    // A list item set inline is isolated by the user agent's sheet; the
    // space before its end goes with the line's end, as anywhere else.
    for (final edges in ['', 'padding:0 3px;border:1px solid']) {
      final rects = rectsOf(
        '<div id="d" style="width:300px;font:10px Ahem">aaaa '
        '<li id="s" style="display:inline;$edges">bbb </li></div>',
      );
      final extra = switch (edges.isEmpty) {
        true => 0,
        false => 8,
      };
      expect(rects.single.width, closeTo(30 + extra, 0.01));
    }
  });

  test('mid-line the end of an isolated box after a space keeps it', () {
    final rects = rectsOf(
      '<div id="d" style="width:300px;font:10px Ahem">aaaa '
      '<li id="s" style="display:inline">bbb </li>cccc</div>',
    );
    expect(rects.single.width, closeTo(40, 0.01));
  });
}
