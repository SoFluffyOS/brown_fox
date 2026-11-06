import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide and one em tall with `line-height: 1`, so
/// at 10px each letter is 10px wide and each line 10px tall. The first
/// formatted line of a block is written in its `::first-line` styles. Each
/// letter is read as its left, the bottom of its line's text and its width.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 'font:10px/1 Ahem;margin:0';

  List<double> across(List<double> letter) => [letter[0], letter[2]];

  List<double> letter(FluffyDocument doc, String id, int child, int at) {
    final text = doc.arena.firstChildIdx[doc.byId(id)];
    var node = text;
    for (var index = 0; index < child; index++) {
      node = doc.arena.nextSiblingIdx[node];
    }
    final rect = ClientRects(doc.layout).textRects(node, at, at + 1).first;
    return [
      for (final value in [rect.left, rect.bottom, rect.width])
        (value * 100).roundToDouble() / 100,
    ];
  }

  test('the first line takes the size of its ::first-line style and breaks '
      'by it; the lines after keep the block\'s', () {
    final doc = layoutHtml(
      '<p id="p" style="width:100px;$font">aaaa bbbb cccc dddd</p>',
      css: '#p::first-line { font-size: 20px }',
    );
    expect(across(letter(doc, 'p', 0, 0)), [0, 20]);
    // "bbbb" does not fit after "aaaa " at 20px: it starts the next line,
    // which "cccc" shares at 10px.
    expect(letter(doc, 'p', 0, 5), [0, 30, 10]);
    expect(letter(doc, 'p', 0, 10), [50, 30, 10]);
    expect(doc.boxOf('p').height, 40);
  });

  test('an inline element on the first line inherits from the line what it '
      'does not set itself', () {
    final doc = layoutHtml(
      '<p id="p" style="width:300px;$font">aa <b id="b">bb</b> '
      '<i id="i" style="font-size:30px">cc</i></p>',
      css: '#p::first-line { font-size: 20px }',
    );
    expect(across(letter(doc, 'b', 0, 0)), [60, 20]);
    expect(letter(doc, 'i', 0, 0)[2], 30);
  });

  test('the first line of a block is the first line of the block it starts '
      'too', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;$font"><p id="p" style="margin:0">'
      'aa bb</p><p id="q" style="margin:0">cc</p></div>',
      css: '#d::first-line { font-size: 20px }',
    );
    expect(across(letter(doc, 'p', 0, 0)), [0, 20]);
    expect(letter(doc, 'q', 0, 0), [0, 30, 10]);
  });

  test('a block that does not start its parent has no first line of its', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;$font">xx<p id="p" style="margin:0">'
      'aa</p></div>',
      css: '#d::first-line { font-size: 20px }',
    );
    expect(across(letter(doc, 'd', 0, 0)), [0, 20]);
    expect(letter(doc, 'p', 0, 0), [0, 30, 10]);
  });

  test('text set to no letter spacing inside spaced text is not spaced', () {
    final doc = layoutHtml(
      '<p style="width:400px;$font;letter-spacing:3px">aa '
      '<span id="s" style="letter-spacing:0">bb</span> cc</p>',
    );
    expect(letter(doc, 's', 0, 0)[2], 10);
  });
}
