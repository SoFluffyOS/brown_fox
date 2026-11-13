import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// A file input is as wide as 34 zero digits of its font, rounded up to a
// whole pixel, and as tall as the button it holds (the font's own line
// height, 1px of padding and a 2px border above and below), with no padding
// or border of its own, as headless Chrome sizes it (253 by 21 at 13.33px
// Liberation Sans, 505 by 37 at 26.66px). Ahem draws every glyph a font
// size wide, its ascent and descent four fifths and one fifth of it.
void main() {
  FluffyDocument page(String html) {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
        aliases: const {},
      ),
    );
    document.extraSheets.add(
      'html { font-size: 10px } body { margin: 0 } '
      'input { font: 10px sans-serif }',
    );
    document.loadString(html);
    document.pump(800, 600);
    return document;
  }

  (double, double) size(FluffyDocument document, String id) {
    final node = document.byId(id);
    return (document.layout.width(node), document.layout.height(node));
  }

  test('34 zeros wide and as tall as its button', () {
    final document = page(
      '<input id="a" type="file"><br>'
      '<input id="b" type="file" style="font-size:20px"><br>'
      '<input id="c" type="file" multiple>',
    );
    expect(size(document, 'a'), (340, 16));
    expect(size(document, 'b'), (680, 26));
    expect(size(document, 'c'), (340, 16));
  });

  test('a width of its own still sizes it', () {
    final document = page('<input id="a" type="file" style="width:100px">');
    expect(document.layout.width(document.byId('a')), 100);
  });
}
