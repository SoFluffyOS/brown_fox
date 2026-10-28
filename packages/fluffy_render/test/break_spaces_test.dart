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
/// Chrome breaks the lines of `white-space: break-spaces` inside a run of
/// spaces and never lets a space hang past the end of a line (checked with
/// tool/line_probe.sh, page prewrap, rows b1 to b18).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String box(String space, String text) =>
      '<div id="d" style="width:50px;font:10px/10px Ahem;'
      'white-space:$space">$text</div>';

  test('a run of spaces breaks where the line is full', () {
    final doc = layoutHtml(box('break-spaces', 'aa         bb'));
    // aa and three spaces, five spaces, a space and bb.
    expect(doc.boxOf('d').height, 30);
  });

  test('pre-wrap lets the run hang and breaks after it', () {
    final doc = layoutHtml(box('pre-wrap', 'aa         bb'));
    expect(doc.boxOf('d').height, 20);
  });

  test('a space at the end of a line takes room instead of hanging', () {
    final doc = layoutHtml(box('break-spaces', 'a        '));
    expect(doc.boxOf('d').height, 20);
    expect(layoutHtml(box('pre-wrap', 'a        ')).boxOf('d').height, 10);
  });

  test('a single space between words still breaks after it', () {
    final doc = layoutHtml(box('break-spaces', 'aaa bbb ccc'));
    expect(doc.boxOf('d').height, 30);
  });

  test('the rects of text are counted in the characters it was written in', () {
    final doc = layoutHtml(box('break-spaces', 'a        '));
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout);
    expect(_all(rects.textRects(text, 0, 9)), [
      [0, 0, 50, 10],
      [0, 10, 40, 10],
    ]);
    expect(_all(rects.textRects(text, 1, 5)), [
      [10, 0, 40, 10],
    ]);
    expect(_all(rects.textRects(text, 5, 9)), [
      [0, 10, 40, 10],
    ]);
  });

  test('a word wider than the line overflows it, spaces after it break', () {
    final doc = layoutHtml(box('break-spaces', 'aaaaaaaa   bb'));
    // The word and the space after it, then two spaces and bb.
    expect(doc.boxOf('d').height, 20);
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    expect(_all(ClientRects(doc.layout).textRects(text, 0, 13)), [
      [0, 0, 90, 10],
      [0, 10, 40, 10],
    ]);
  });

  test(
    'a tab is a stop of eight spaces, past the line when nothing breaks',
    () {
      // The tab stops at 80px, past the 50px line, and nothing before it lets
      // the line break.
      expect(layoutHtml(box('break-spaces', 'a\t')).boxOf('d').height, 10);
    },
  );

  group('min-content', () {
    double minWidth(String text) => layoutHtml(
      '<div id="d" style="width:min-content;font:10px/10px Ahem;'
      'white-space:break-spaces">$text</div>',
    ).boxOf('d').width;

    test('is the widest word with the space after it, which cannot hang', () {
      expect(minWidth('aa bbb cc'), 40);
      expect(minWidth('aaaa bbb'), 50);
    });

    test('takes one space of a run, as a line may break after each', () {
      expect(minWidth('aa     bbb'), 30);
      expect(minWidth('aaaa     bb'), 50);
    });

    test('has no space to count after the last word', () {
      expect(minWidth('aa bbbb'), 40);
    });
  });
}
