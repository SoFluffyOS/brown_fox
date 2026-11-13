import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide. A block's `::first-letter` is a box of its
/// own laid out before the rest of the text, as Chrome lays it out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The first rect of the text of [id] past the letters its first-letter
  /// box shows.
  List<double> firstRect(FluffyDocument doc, String id) {
    final arena = doc.layout.arena;
    final text = arena.firstChildIdx[doc.byId(id)];
    final length = arena.textOf(text).length;
    final cut = arena.textCuts[text] ?? 0;
    final rect = ClientRects(doc.layout).textRects(text, cut, length).first;
    return [rect.left, rect.top, rect.width];
  }

  test('the rects of a text list its first letter first', () {
    final doc = layoutHtml(
      '<p id="p" style="margin:0;width:200px;font:10px/10px Ahem">'
      ' Abc def</p>',
      css: 'p::first-letter { font-size: 20px }',
    );
    final arena = doc.layout.arena;
    final text = arena.firstChildIdx[doc.byId('p')];
    final rects = ClientRects(doc.layout);
    final all = rects.textRects(text, 0, arena.textOf(text).length);
    expect(all, hasLength(2));
    expect(all[0].left, closeTo(0, 0.01));
    expect(all[0].width, closeTo(20, 0.01));
    expect(all[1].left, closeTo(20, 0.01));
    expect(all[1].width, closeTo(60, 0.01));
    // The letter alone, from the white space before it on.
    final letter = rects.textRects(text, 0, 2);
    expect(letter, hasLength(1));
    expect(letter[0].width, closeTo(20, 0.01));
  });

  test('a drop cap lists its letter on its own lines', () {
    final doc = layoutHtml(
      '<p id="p" style="margin:0;width:200px;font:10px/10px Ahem">'
      'Abc def ghi</p>',
      css:
          'p::first-letter { float: left; font-size: 30px; '
          'line-height: 30px }',
    );
    final arena = doc.layout.arena;
    final text = arena.firstChildIdx[doc.byId('p')];
    final all = ClientRects(
      doc.layout,
    ).textRects(text, 0, arena.textOf(text).length);
    expect(all.first.left, closeTo(0, 0.01));
    expect(all.first.width, closeTo(30, 0.01));
    expect(all[1].left, closeTo(30, 0.01));
  });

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
