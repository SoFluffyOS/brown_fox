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
/// Chrome puts the letter spacing after each character, so a line starts
/// with its first glyph and ends with the room after its last (checked with
/// tool/line_probe.sh, page letterspacing).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String box(String style, String text, {String width = '400px'}) =>
      '<div id="d" style="width:$width;font:10px/10px Ahem;$style">$text</div>';

  List<List<double>> rectsOf(String html) {
    final doc = layoutHtml(html);
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    return _all(ClientRects(doc.layout).textRects(text, 0, 100));
  }

  test('a line starts with its first glyph, not half the room before it', () {
    expect(rectsOf(box('letter-spacing:4px', 'aa bb')), [
      [0, 0, 70, 10],
    ]);
  });

  test('every line of a wrapped paragraph does', () {
    expect(rectsOf(box('letter-spacing:4px', 'aa bb cc', width: '80px')), [
      [0, 0, 70, 10],
      [0, 10, 28, 10],
    ]);
  });

  test('a negative room does too', () {
    expect(rectsOf(box('letter-spacing:-2px', 'aa bb')), [
      [0, 0, 40, 10],
    ]);
  });

  test('a box at the start of a line stands at its edge', () {
    final doc = layoutHtml(
      box(
        'letter-spacing:4px',
        '<span id="s" style="display:inline-block;width:20px;height:10px">'
            '</span>aa',
      ),
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('s')).left, 0);
  });

  test('a line aligned to the right is where it was', () {
    expect(rectsOf(box('letter-spacing:4px;text-align:right', 'aa bb')), [
      [330, 0, 70, 10],
    ]);
  });

  test('a span with a room of its own in the line leaves its start', () {
    final doc = layoutHtml(
      box(
        'letter-spacing:4px',
        'aa <span id="s" style="letter-spacing:8px">bb</span>',
      ),
    );
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    expect(ClientRects(doc.layout).textRects(text, 0, 3).single.left, 0);
  });

  test('a span that starts the line starts it with its own room', () {
    final doc = layoutHtml(
      box(
        'letter-spacing:4px',
        '<span id="s" style="letter-spacing:8px">bb</span>cc',
      ),
    );
    final text = doc.arena.firstChildIdx[doc.byId('s')];
    expect(
      _all(ClientRects(doc.layout).textRects(text, 0, 2)),
      [
        [0, 0, 36, 10],
      ],
    );
  });

  test('so does an underlined separator, whose word spacing is its room', () {
    expect(
      rectsOf(
        box(
          'word-spacing:10px;white-space:pre;text-decoration:underline',
          '  aa',
        ),
      ),
      [
        [0, 0, 60, 10],
      ],
    );
  });

  test('a later line that starts with a span of its own spacing does', () {
    final doc = layoutHtml(
      box('', 'aa<br><span id="s" style="letter-spacing:8px">bb</span> c'),
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('s'))), [
      [0, 10, 36, 10],
    ]);
  });

  test('a box before the first spaced glyph moves with its line', () {
    final doc = layoutHtml(
      box(
        '',
        '<span id="b" style="display:inline-block;width:20px;height:10px">'
            '</span><span id="s" style="letter-spacing:6px">ab</span>',
      ),
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('b')).left, 0);
    final rect = ClientRects(doc.layout).of(doc.byId('s')).single;
    expect(rect.left, 20);
    expect(rect.width, closeTo(32, 0.01));
  });

  test('the controls that isolate an inline box take no spacing', () {
    // A list item set inline is isolated by the user agent's sheet; Chrome
    // spaces only its letters, so the box before stands where it ends.
    final doc = layoutHtml(
      box(
        'letter-spacing:3px',
        '<li style="display:inline"><span id="b" style="display:inline-block;'
            'width:20px;height:10px"></span></li><span id="a" '
            'style="display:inline-block;width:20px;height:10px"></span>',
      ),
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('b')).left, 0);
    expect(doc.layout.borderBoxInDocument(doc.byId('a')).left, 20);
  });
}
