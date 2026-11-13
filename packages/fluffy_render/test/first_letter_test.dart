import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide. A block's `::first-letter` is a box of its
/// own laid out before the rest of the text, as Chrome lays it out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> firstRect(FluffyDocument doc, String id) {
    final text = doc.layout.arena.firstChildIdx[doc.byId(id)];
    final length = doc.layout.arena.textOf(text).length;
    final rect = ClientRects(doc.layout).textRects(text, 0, length).first;
    return [rect.left, rect.top, rect.width];
  }

  test('a first letter in its own font size starts the line', () {
    final doc = layoutHtml(
      '<p id="p" style="margin:0;width:200px;font:10px/10px Ahem">Abc def</p>',
      css: 'p::first-letter { font-size: 20px }',
    );
    // The letter is 20px wide; the rest of the text follows it.
    final rest = firstRect(doc, 'p');
    expect(rest[0], closeTo(20, 0.01));
    expect(rest[2], closeTo(60, 0.01));
  });

  test('a floated first letter is a drop cap the lines stand beside', () {
    final doc = layoutHtml(
      '<p id="p" style="margin:0;width:200px;font:10px/10px Ahem">'
      'Abc def ghi</p>',
      css:
          'p::first-letter { float: left; font-size: 30px; '
          'line-height: 30px }',
    );
    final rest = firstRect(doc, 'p');
    expect(rest[0], closeTo(30, 0.01));
    expect(rest[1], closeTo(0, 0.01));
  });

  test('the first letter of a first inline child is laid out there', () {
    final doc = layoutHtml(
      '<div style="width:200px;font:10px/10px Ahem">'
      '<em id="e">Abc</em> def</div>',
      css: 'div::first-letter { font-size: 20px }',
    );
    final rest = firstRect(doc, 'e');
    expect(rest[0], closeTo(20, 0.01));
    expect(rest[2], closeTo(20, 0.01));
  });

  test('a drop cap reaches into the first paragraph of an article', () {
    final doc = layoutHtml(
      '<article style="width:200px;font:10px/10px Ahem">'
      '<p id="p" style="margin:0">Abc def ghi</p></article>',
      css:
          'article::first-letter { float: left; font-size: 30px; '
          'line-height: 30px }',
    );
    final rest = firstRect(doc, 'p');
    expect(rest[0], closeTo(30, 0.01));
    expect(rest[1], closeTo(0, 0.01));
  });

  test('a paragraph without the rule keeps its first letter', () {
    final doc = layoutHtml(
      '<p id="p" style="margin:0;width:200px;font:10px/10px Ahem">Abc</p>',
      css: 'div::first-letter { font-size: 20px }',
    );
    final rest = firstRect(doc, 'p');
    expect(rest[0], closeTo(0, 0.01));
    expect(rest[2], closeTo(30, 0.01));
  });
}
