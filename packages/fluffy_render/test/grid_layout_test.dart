import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Rect box(FluffyDocument doc, String id) =>
    doc.layout.borderBoxInDocument(doc.byId(id));

FluffyDocument page(String html, {String css = '', double width = 400}) =>
    layoutHtml(html, css: css, width: width);

void main() {
  test('a track bigger than the grid overflows both ways when the tracks '
      'are centred', () {
    final doc = page(
      '<!DOCTYPE html><body style="margin:0"><div id="g" style="display:grid;'
      'height:40px;align-content:center"><div id="i" style="height:60px">'
      '</div></div>',
    );
    expect(box(doc, 'i').top - box(doc, 'g').top, -10);
  });

  test('a scroll container does not widen an auto track', () {
    final doc = page(
      '<div class="g"><div id="a" class="s"><div class="w"></div></div></div>'
      '<div class="g"><div id="b"><div class="w"></div></div></div>',
      css:
          '.g { display: grid; width: 200px } .s { overflow-x: auto } '
          '.w { width: 500px; height: 10px }',
      width: 400,
    );
    expect(box(doc, 'a').width, 200);
    expect(box(doc, 'b').width, 500);
  });

  test('a right-to-left grid lays its columns from the right', () {
    final doc = page(
      '<div class="g" dir="rtl"><div id="a">a</div><div id="b" class="m">b</div>'
      '<div id="c" class="s">c</div></div>',
      css:
          '.g { display: grid; grid-template-columns: 100px 120px 50px; '
          'width: 400px } .m { margin-left: 10px } '
          '.s { justify-self: start; width: 20px }',
      width: 400,
    );
    // Chrome: the first column at the right edge, the margin on the left
    // of the second item, a start-aligned item at the right of its area.
    expect(box(doc, 'a').left, 300);
    expect(box(doc, 'a').width, 100);
    expect(box(doc, 'b').left, 190);
    expect(box(doc, 'b').width, 110);
    expect(box(doc, 'c').left, 160);
  });

  test('fixed and fr columns share the width', () {
    final doc = page(
      '<div class="g"><div id="a">a</div><div id="b">b</div><div id="c">c</div></div>',
      css: '.g { display: grid; grid-template-columns: 100px 1fr 2fr }',
      width: 400,
    );
    expect(box(doc, 'a').left, 0);
    expect(box(doc, 'a').width, 100);
    expect(box(doc, 'b').left, 100);
    expect(box(doc, 'b').width, 100);
    expect(box(doc, 'c').left, 200);
    expect(box(doc, 'c').width, 200);
  });

  test('items wrap to new rows and gaps separate tracks', () {
    final doc = page(
      '<div class="g"><div id="a" style="height:20px"></div><div id="b" style="height:20px"></div>'
      '<div id="c" style="height:30px"></div></div>',
      css:
          '.g { display: grid; grid-template-columns: 1fr 1fr; gap: 10px 20px }',
      width: 220,
    );
    expect(box(doc, 'a').width, 100);
    expect(box(doc, 'b').left, 120);
    expect(box(doc, 'c').top, 30);
    expect(box(doc, 'c').height, 30);
    expect(doc.layout.borderBoxInDocument(doc.byTag('div')).height, 60);
  });

  test('named areas place items', () {
    final doc = page(
      '<div class="g"><div id="h">h</div><div id="s">s</div><div id="m">m</div></div>',
      css:
          '.g { display: grid; grid-template-columns: 100px 1fr; grid-template-rows: 20px 40px;'
          " grid-template-areas: 'head head' 'side main' }"
          '#h { grid-area: head } #s { grid-area: side } #m { grid-area: main }',
      width: 300,
    );
    expect(box(doc, 'h'), const Rect.fromLTWH(0, 0, 300, 20));
    expect(box(doc, 's'), const Rect.fromLTWH(0, 20, 100, 40));
    expect(box(doc, 'm'), const Rect.fromLTWH(100, 20, 200, 40));
  });

  test('line numbers and spans place items', () {
    final doc = page(
      '<div class="g"><div id="a" style="grid-column: 2 / span 2; grid-row: 2"></div>'
      '<div id="b" style="grid-column: 1"></div></div>',
      css:
          '.g { display: grid; grid-template-columns: repeat(3, 50px); grid-auto-rows: 10px }',
      width: 300,
    );
    expect(box(doc, 'a'), const Rect.fromLTWH(50, 10, 100, 10));
    expect(box(doc, 'b'), const Rect.fromLTWH(0, 0, 50, 10));
  });

  test('minmax with auto-fill repeats as many tracks as fit', () {
    final doc = page(
      '<div class="g"><div id="a" style="height:10px"></div><div id="b" style="height:10px"></div>'
      '<div id="c" style="height:10px"></div></div>',
      css:
          '.g { display: grid; grid-template-columns: repeat(auto-fill, minmax(100px, 1fr)) }',
      width: 250,
    );
    expect(box(doc, 'a').width, 125);
    expect(box(doc, 'b').left, 125);
    expect(box(doc, 'c').top, 10);
  });

  test('auto-fit collapses empty tracks so items grow', () {
    final doc = page(
      '<div class="g"><div id="a" style="height:10px"></div></div>',
      css:
          '.g { display: grid; grid-template-columns: repeat(auto-fit, minmax(100px, 1fr)) }',
      width: 300,
    );
    expect(box(doc, 'a').width, 300);
  });

  test('auto tracks size to content and share leftover space', () {
    final doc = page(
      '<div class="g"><div id="a">abcd</div><div id="b">x</div></div>',
      css: '.g { display: grid; grid-template-columns: auto auto }',
      width: 200,
    );
    expect(box(doc, 'a').width, greaterThanOrEqualTo(40));
    expect(box(doc, 'a').width + box(doc, 'b').width, 200);
  });

  test('items stretch to the row height unless aligned', () {
    final doc = page(
      '<div class="g"><div id="a" style="height:40px"></div><div id="b"></div>'
      '<div id="c" style="align-self:center;height:10px"></div></div>',
      css: '.g { display: grid; grid-template-columns: 1fr 1fr 1fr }',
      width: 300,
    );
    expect(box(doc, 'b').height, 40);
    expect(box(doc, 'c').top, 15);
  });

  test('column flow fills down first', () {
    final doc = page(
      '<div class="g"><div id="a"></div><div id="b"></div><div id="c"></div></div>',
      css:
          '.g { display: grid; grid-template-rows: 10px 10px; grid-auto-flow: column; grid-auto-columns: 50px }',
      width: 300,
    );
    expect(box(doc, 'a').topLeft, Offset.zero);
    expect(box(doc, 'b').topLeft, const Offset(0, 10));
    expect(box(doc, 'c').topLeft, const Offset(50, 0));
  });

  test('justify-content centers the tracks', () {
    final doc = page(
      '<div class="g"><div id="a" style="height:10px"></div></div>',
      css:
          '.g { display: grid; grid-template-columns: 100px; justify-content: center }',
      width: 300,
    );
    expect(box(doc, 'a').left, 100);
  });

  test('an inline grid shrinks to its tracks', () {
    final doc = page(
      '<span class="g" id="g"><span id="a" style="display:block;width:30px;height:10px"></span>'
      '<span id="b" style="display:block;width:40px;height:10px"></span></span>',
      css: '.g { display: inline-grid; grid-template-columns: auto auto }',
      width: 300,
    );
    expect(box(doc, 'g').width, 70);
  });

  test('the shorthand grid-template reads rows, areas and columns', () {
    final doc = page(
      '<div class="g"><div id="a">a</div><div id="b">b</div></div>',
      css:
          ".g { display: grid; grid-template: 'a b' 20px / 50px 1fr } #a { grid-area: a } #b { grid-area: b }",
      width: 200,
    );
    expect(box(doc, 'a'), const Rect.fromLTWH(0, 0, 50, 20));
    expect(box(doc, 'b'), const Rect.fromLTWH(50, 0, 150, 20));
  });

  test('area names are case sensitive', () {
    final doc = page(
      '<div class="g"><div id="a" style="grid-area: pageContent">a</div></div>',
      css:
          ".g { display: grid; grid-template-columns: 50px 1fr; grid-template-areas: 'side pageContent' }",
      width: 200,
    );
    expect(box(doc, 'a').left, 50);
  });

  test('fit-content tracks size to their content, not to the limit', () {
    // Ahem glyphs are one em wide: "ab" is 20px, the long text 140px.
    final doc = page(
      '<div class="g"><span id="a">ab</span><span id="b">abcd efgh ijkl</span>'
      '<span id="c">c</span><span id="d">d</span><span id="e">e</span>'
      '<span id="f">f</span></div>',
      css:
          '.g { display: grid; grid-template-columns: fit-content(200px) fit-content(100px) 1fr }',
      width: 400,
    );
    expect(box(doc, 'a').width, 20);
    expect(box(doc, 'b').left, 20);
    expect(box(doc, 'b').width, 100);
    expect(box(doc, 'c').left, 120);
    expect(box(doc, 'f').left, 120);
  });

  test(
    'bare text in a grid becomes an anonymous item that is laid out and painted',
    () async {
      final doc = page(
        '<div class="g">01<span id="s">x</span></div>',
        css:
            '.g { display: grid; grid-template-columns: 50px 1fr; font: 10px Ahem; color: #000 }',
        width: 200,
      );
      final grid = doc.layout.borderBoxInDocument(doc.byTag('div'));
      expect(grid.height, 10);
      // The span is the second item, after the text's own column.
      expect(box(doc, 's').left, 50);
      final pixels = await renderPixels(doc, width: 200, height: 40);
      var dark = 0;
      for (var y = 0; y < 10; y++) {
        for (var x = 0; x < 50; x++) {
          if ((pixels.at(x, y) & 0xFF) < 100) dark++;
        }
      }
      expect(dark, greaterThan(100));
    },
  );

  test('white space between grid items is not an item, even when preserved', () {
    final doc = page(
      '<div class="g"><span id="a">x</span>\n  <span id="b">y</span>\n</div>',
      css:
          '.g { display: grid; grid-template-columns: 30px 30px; white-space: pre; font: 10px Ahem }',
      width: 200,
    );
    expect(box(doc, 'a').left, 0);
    expect(box(doc, 'b').left, 30);
    expect(doc.layout.borderBoxInDocument(doc.byTag('div')).height, 10);
  });

  group('intrinsic contributions', () {
    const items =
        '<div id="a">alpha beta gamma</div><div id="b"><p>delta epsilon</p></div>';

    test('items in fixed tracks are not measured for their content', () {
      final doc = page(
        '<div class="g">$items</div>',
        css:
            '.g { display: grid; grid-template-columns: 100px minmax(0, 1fr); '
            'font: 10px Ahem }',
        width: 300,
      );
      expect(box(doc, 'a').width, 100);
      expect(box(doc, 'b').width, 200);
      expect(doc.layout.measuredParagraphs, 0);
    });

    test('items in content-sized tracks still are', () {
      final doc = page(
        '<div class="g">$items</div>',
        css:
            '.g { display: grid; grid-template-columns: min-content 1fr; '
            'font: 10px Ahem }',
        width: 300,
      );
      expect(box(doc, 'a').width, 50);
      expect(doc.layout.measuredParagraphs, greaterThan(0));
    });
  });

  test('a line name matches the -start and -end lines of the area it names', () {
    final doc = layoutHtml(
      '<div style="display:grid;column-gap:20px;width:800px;'
      'grid-template-columns:minmax(0,1fr) [decoration-start title-start] '
      'repeat(2,60px) [title-end content-start] repeat(3,60px) [content-end] '
      'minmax(0,1fr)"><div id="t" style="grid-column:title;height:10px"></div>'
      '<div id="c" style="grid-column:content;height:10px"></div></div>',
    );
    expect(doc.boxOf('t').width, 140);
    expect(doc.boxOf('c').width, 220);
    expect(doc.boxOf('c').x - doc.boxOf('t').x, 160);
  });

  test('a stretched item keeps to its max-height, a calc() of the viewport '
      'height included', () {
    final doc = page(
      '<div style="display:grid;grid-template-columns:50px 50px">'
      '<div id="side" style="max-height:calc(100vh - 500px);overflow:auto">'
      '<div style="height:400px"></div></div>'
      '<div style="height:300px"></div></div>',
    );
    expect(doc.boxOf('side').height, 100);
  });

  test('fr rows taller than the max-height share what it leaves, a '
      'scrolling item keeping only its padding', () {
    final doc = layoutHtml(
      '<div id="g" style="display:grid;grid-template-rows:min-content 1fr '
      'min-content;max-height:100px">'
      '<p id="a" style="margin:0;height:20px"></p>'
      '<ul id="u" style="margin:0;padding:8px;overflow-y:auto">'
      '<li style="height:50px"></li></ul>'
      '<div id="c" style="height:200px"></div></div>',
    );
    expect(doc.boxOf('u').height, 16);
    expect(doc.boxOf('c').y, 36);
    expect(doc.boxOf('g').height, 100);
  });

  // Numbers from headless Chrome.
  const rows =
      '.g { display: grid; grid-template-columns: 2fr 1.2fr; '
      'grid-template-rows: minmax(0, 1fr) auto; gap: 16px; width: 400px }';

  test('a percentage height is of the item\'s grid area, and counts as auto '
      'while the rows are sized', () {
    final doc = page(
      '<!DOCTYPE html><body style="margin:0"><div class="g" '
      'style="height:200px"><div id="a">a</div><div id="b" '
      'style="height:100%"></div></div>',
      css: rows,
    );
    expect(box(doc, 'a').height, 184);
    expect(box(doc, 'b').height, 184);
  });

  test('a flexible row of a grid of no set height is as tall as its items, '
      'whatever its least size', () {
    final doc = page(
      '<!DOCTYPE html><body style="margin:0"><div id="g" class="g">'
      '<div id="a">a</div><div style="height:50px"></div></div>',
      css: rows,
    );
    expect(box(doc, 'a').height, 50);
    expect(box(doc, 'g').height, 66);
  });
}
