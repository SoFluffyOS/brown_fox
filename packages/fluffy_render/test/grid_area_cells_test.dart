import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The cells of a grid-template-areas string are names and runs of dots,
// with or without white space between them, and its strings may touch, as
// a minifier writes them (lego.com's footer: "p03 p03.p08 p08""p09 ...").
// Split at white space alone, "p03.p08" was one cell, the rows came out
// uneven, and every item lost its area.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dots and names touching in an area string are cells of their own', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="display:grid;width:500px;'
      'grid-template-columns:repeat(5,100px);grid-auto-rows:10px;'
      'grid-template-areas:\'a a.b b\'\'c c c c c\'">'
      '<div id="c" style="grid-area:c"></div>'
      '<div id="b" style="grid-area:b"></div>'
      '<div id="a" style="grid-area:a"></div></div>',
    );
    expect(doc.rect('a'), [0, 0, 200, 10]);
    expect(doc.rect('b'), [300, 0, 200, 10]);
    expect(doc.rect('c'), [0, 10, 500, 10]);
  });
}
