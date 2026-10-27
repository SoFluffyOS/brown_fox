import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const css = 'input { padding: 0; border: 0; font-size: 20px }';

  test('a text input is as tall as its line-height when that is larger', () {
    final doc = layoutHtml(
      '<input id="a"><input id="b" style="line-height:40px">'
      '<input id="c" style="line-height:10px">',
      css: css,
    );
    expect(doc.boxOf('b').height, 40);
    expect(doc.boxOf('c').height, doc.boxOf('a').height);
  });

  test('a button takes exactly the line-height it is given', () {
    final doc = layoutHtml(
      '<input id="a" type="submit" value="x" style="line-height:40px">'
      '<input id="b" type="submit" value="x" style="line-height:10px">',
      css: css,
    );
    expect(doc.boxOf('a').height, 40);
    expect(doc.boxOf('b').height, 10);
  });

  test('a text input is a little wider than size times the average glyph', () {
    final doc = layoutHtml('<input id="a" size="10">', css: css);
    // Chrome's width for Liberation Sans, the font of its sans-serif: nine
    // average glyphs, 12 pixels each as 11.59 is past a half, and the
    // widest, 37.
    expect(doc.boxOf('a').width, 145);
  });

  test('an input button is as wide as its label in its font', () {
    final doc = layoutHtml(
      '<input id="a" type="submit" value="abcd">'
      '<input id="b" type="reset">',
      css: css,
    );
    // Ahem draws every glyph a font size wide.
    expect(doc.boxOf('a').width, closeTo(80, 0.5));
    expect(doc.boxOf('b').width, closeTo(100, 0.5));
  });

  test('text beside a control sits on the baseline of the control text', () {
    final doc = layoutHtml(
      '<div id="d" style="font-size:20px"><input id="a" '
      'style="line-height:60px"> after</div>',
      css: css,
    );
    // Hanging off the bottom edge would add the descent below a 60px box.
    expect(doc.boxOf('d').height, closeTo(60, 0.5));
    expect(doc.boxOf('a').y, 0);
  });

  FluffyDocument page(
    String html, {
    String? sansSerif,
    Map<String, String>? aliases,
  }) {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: sansSerif ?? 'Ahem',
        monospace: sansSerif ?? 'Ahem',
        serif: 'Ahem',
        aliases: aliases ?? const {},
      ),
    );
    document.extraSheets.add(
      'html { font-size: 10px } body { margin: 0 } '
      'input, textarea { padding: 0; border: 0; line-height: 20px }',
    );
    document.loadString(html);
    document.pump(800, 600);
    return document;
  }

  test('a text input is as wide as Chrome makes it at every font size', () {
    // Widths Chrome gave Liberation Sans at 20 characters, by font size.
    const chrome = {13: 176, 14: 181, 16: 207, 20: 265, 24: 310, 32: 420};
    chrome.forEach((fontSize, width) {
      final doc = page(
        '<input id="a" style="font-size:${fontSize}px">',
        sansSerif: 'Liberation Sans',
      );
      expect(doc.boxOf('a').width, width, reason: 'at ${fontSize}px');
    });
  });

  test('a text input as wide as Chrome makes it for any size', () {
    const chrome = {1: 30, 2: 40, 3: 49, 5: 68, 10: 114, 30: 299, 60: 578};
    chrome.forEach((size, width) {
      final doc = page(
        '<input id="a" size="$size" style="font-size:16px">',
        sansSerif: 'Liberation Sans',
      );
      expect(doc.boxOf('a').width, width, reason: 'size $size');
    });
  });

  test('the widths of the font are the ones its family is known by', () {
    // Chrome: DejaVu Sans is 200 wide at 16px, Noto Sans 231.
    final dejavu = page(
      '<input id="a" style="font-size:16px">',
      sansSerif: 'DejaVu Sans',
    );
    expect(dejavu.boxOf('a').width, 200);
    final noto = page(
      '<input id="a" style="font-size:16px">',
      sansSerif: 'Noto Sans',
    );
    expect(noto.boxOf('a').width, 231);
  });

  test('size is read as a positive number and ignored by a number field', () {
    const chrome = {
      '0': 207,
      '-1': 207,
      'abc': 207,
      '3.5': 49,
      '5abc': 68,
      ' 7': 86,
      '+9': 105,
    };
    chrome.forEach((size, width) {
      final doc = page(
        '<input id="a" size="$size" style="font-size:16px">',
        sansSerif: 'Liberation Sans',
      );
      expect(doc.boxOf('a').width, width, reason: 'size "$size"');
    });
    final number = page(
      '<input id="a" type="number" size="10" style="font-size:16px">',
      sansSerif: 'Liberation Sans',
    );
    expect(number.boxOf('a').width, 207);
    final sized = page(
      '<input id="a" width="100" style="font-size:16px">',
      sansSerif: 'Liberation Sans',
    );
    expect(sized.boxOf('a').width, 207);
  });

  test('a family a browser does not trust is sized by the width of 0', () {
    // Helvetica is one of them, so the field is 20 zeros wide with nothing
    // for a widest glyph: Ahem draws a 0 one em wide.
    final doc = page(
      '<input id="a" style="font:16px Helvetica, Arial">'
      '<input id="b" style="font:16px Arial, Helvetica">',
      aliases: {'helvetica': 'Ahem', 'arial': 'Ahem'},
    );
    expect(doc.boxOf('a').width, 320);
    // A name it trusts is sized by its font's own widths.
    expect(doc.boxOf('b').width, 207);
  });

  test('a text area is cols average glyphs wide and rows lines tall', () {
    final doc = page(
      '<textarea id="a" style="font-size:16px"></textarea>'
      '<textarea id="b" cols="3.5" rows="3" style="font-size:16px"></textarea>'
      '<textarea id="c" cols="0" rows="-1" style="font-size:16px"></textarea>'
      '<textarea id="d" style="font-size:16px;overflow:hidden"></textarea>'
      '<textarea id="e" style="font-size:16px;overflow:scroll"></textarea>',
      sansSerif: 'Liberation Sans',
    );
    // Chrome: 186 for the glyphs and 15 for the scrollbar.
    expect([doc.boxOf('a').width, doc.boxOf('a').height], [201, 40]);
    expect([doc.boxOf('b').width, doc.boxOf('b').height], [43, 60]);
    expect([doc.boxOf('c').width, doc.boxOf('c').height], [201, 40]);
    expect(doc.boxOf('d').width, 186);
    expect([doc.boxOf('e').width, doc.boxOf('e').height], [201, 55]);
  });
}
