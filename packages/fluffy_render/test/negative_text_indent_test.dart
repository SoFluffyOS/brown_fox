import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A negative text-indent starts the first line left of the content box with
// that much more room, and the lines after it at the content box, as Chrome
// lays them out (line probe page textindent); recipetineats.com hides the
// name in its logo with `text-indent: -9999px`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The left and right of each line of the first text node of [id], to
  /// the nearest pixel.
  List<(int, int)> lines(FluffyDocument doc, String id) {
    final text = doc.arena.firstChildIdx[doc.byId(id)];
    final rects = ClientRects(doc.layout).textRects(
      text,
      0,
      doc.arena.textOf(text).length,
    );
    return [for (final rect in rects) (rect.left.round(), rect.right.round())];
  }

  test('the first line starts left of the content box', () {
    final doc = layoutHtml(
      '<div id="d" style="margin-left: 100px; text-indent: -30px">abc</div>',
    );
    expect(lines(doc, 'd'), [(70, 100)]);
  });

  test('text that fits the widened first line stays on it', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 50px; text-indent: -9999px">'
      'Recipe Tin Eats</div>',
      css: 'div { line-height: 20px }',
    );
    expect(lines(doc, 'd').first.$1, -9999);
    expect(doc.boxOf('d').height, 20);
  });

  test('the lines after the first start at the content box', () {
    final doc = layoutHtml(
      '<div id="d" style="margin-left: 100px; width: 85px; '
      'text-indent: -30px">aaa bbb ccc ddd eee</div>',
    );
    // The first line has 115px for "aaa bbb ccc", the others 85px.
    expect(lines(doc, 'd'), [(70, 180), (100, 170)]);
  });

  test('a line reading from the right starts past the right edge', () {
    final doc = layoutHtml(
      '<div id="d" style="margin-left: 100px; width: 85px; direction: rtl; '
      'text-indent: -30px">aaa bbb ccc ddd eee</div>',
    );
    expect(lines(doc, 'd'), [(105, 215), (115, 185)]);
  });

  test('a hanging indent stands every line but the first in', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 100px; text-indent: 30px hanging">'
      'aaa bbb ccc ddd eee</div>',
    );
    expect(lines(doc, 'd'), [(0, 70), (30, 100), (30, 60)]);
  });

  test('each-line indents the lines after a forced break', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 200px; text-indent: 20px each-line">'
      'aaa<br>bbb ccc</div>',
    );
    final text = doc.arena.lastChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout).textRects(text, 0, 7);
    expect(lines(doc, 'd'), [(20, 50)]);
    expect(rects.single.left, closeTo(20, 0.01));
  });

  test('the first line beside a float starts left of the float edge', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 120px; text-indent: -20px">'
      '<span style="float: left; width: 30px; height: 30px"></span>'
      'aaa bbb ccc ddd</div>',
      css: 'div { line-height: 10px }',
    );
    final text = doc.arena.lastChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout).textRects(text, 0, 15);
    // The first line has 110px for "aaa bbb ccc", the second starts at the
    // float.
    expect(
      [for (final rect in rects) rect.left],
      [
        closeTo(10, 0.01),
        closeTo(30, 0.01),
      ],
    );
  });

  test('a box sized to its content counts the indent', () {
    final doc = layoutHtml(
      '<div id="a" style="display: inline-block; text-indent: -30px">'
      'aaa bbb</div><br>'
      '<div id="b" style="width: min-content; text-indent: -30px">'
      'aaaaa bbb</div>'
      '<div id="c" style="width: min-content; text-indent: 30px">'
      'aaa bbbbb</div>'
      '<div id="d" style="width: max-content; text-indent: 30px hanging">'
      'aaa bbb</div>'
      '<div id="e" style="width: min-content; text-indent: 30px hanging">'
      'aaa bbb</div>',
    );
    expect(doc.boxOf('a').width, closeTo(40, 0.01));
    expect(doc.boxOf('b').width, closeTo(30, 0.01));
    expect(doc.boxOf('c').width, closeTo(60, 0.01));
    expect(doc.boxOf('d').width, closeTo(70, 0.01));
    expect(doc.boxOf('e').width, closeTo(60, 0.01));
  });

  test('a hanging box sized to its widest line is not raised to its '
      'narrowest', () {
    // The text engine gives a paragraph at least its widest word as its
    // widest line; the line with its first word pulled back is narrower.
    final doc = layoutHtml(
      '<div id="d" style="width: max-content; text-indent: 30px hanging">'
      'a bbb</div>',
    );
    expect(doc.boxOf('d').width, closeTo(50, 0.01));
  });
}
