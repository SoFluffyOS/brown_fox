import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart' as harness;
import 'package:flutter_test/flutter_test.dart';

/// Tables are laid out in standards mode here; quirks mode has its own test.
FluffyDocument layoutHtml(String html, {String css = '', double width = 400}) =>
    harness.layoutHtml('<!doctype html>$html', css: css, width: width);

void main() {
  const reset = 'table { border-spacing: 0 } td, th { padding: 0 }';

  test('a table with no rows or cells is one cell around what it holds, '
      'its text included', () {
    final doc = layoutHtml('<div id="t" style="display:table">abc</div>');
    expect(doc.boxOf('t').width, closeTo(30, 0.01));
    expect(doc.boxOf('t').height, closeTo(10, 0.01));
  });

  test('an inline table stands in its line on the baseline of its first '
      'row', () {
    final doc = layoutHtml(
      '<div id="w">x<span id="t" style="display:inline-table">'
      '<span style="display:table-row"><span style="display:table-cell;'
      'padding-top:20px">c</span></span></span>y</div>',
      css: reset,
    );
    expect(doc.boxOf('t').x, closeTo(10, 0.01));
    expect(doc.boxOf('w').height, closeTo(30, 0.01));
  });

  test('columns size from the widest cell', () {
    final doc = layoutHtml(
      '<table id="t"><tr><td id="a">ab</td><td id="b">abcd</td></tr>'
      '<tr><td id="c">abcdef</td><td id="d">a</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('t').width, 100);
    expect(doc.boxOf('a').width, 60);
    expect(doc.boxOf('b').x, 60);
    expect(doc.boxOf('b').width, 40);
    expect(doc.boxOf('c').y, 10);
  });

  test('a box between cells of a CSS table takes a cell of its own', () {
    final doc = layoutHtml(
      '<div id="t" style="display:table;width:300px">'
      '<div id="a"><div style="height:20px">x</div></div>'
      '<div id="b" style="display:table-cell;width:1%">'
      '<div style="width:50px;height:30px"></div></div></div>',
    );
    // The box stands in an anonymous cell, on the row's baseline: the
    // bottom of the content of the cell beside it, which has no line, as
    // in Chrome.
    expect(doc.boxOf('a').y, 22);
    expect(doc.boxOf('a').x, 0);
    expect(doc.boxOf('a').width, 250);
    expect(doc.boxOf('b').x, 250);
    expect(doc.boxOf('t').height, 42);
  });

  test('boxes in a CSS table with no cells stay blocks', () {
    final doc = layoutHtml(
      '<div id="t" style="display:table;width:300px">'
      '<div id="a" style="height:10px"></div><div id="b">x</div></div>',
    );
    expect(doc.boxOf('a').width, 300);
    expect(doc.boxOf('b').y, 10);
  });

  test('rows take the height of their tallest cell', () {
    final doc = layoutHtml(
      '<table><tr><td id="a" style="height:30px">x</td><td id="b">y</td></tr><tr><td id="c">z</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('b').height, 30);
    expect(doc.boxOf('c').y, 30);
  });

  test('colspan cells span columns', () {
    final doc = layoutHtml(
      '<table id="t"><tr><td id="a">ab</td><td id="b">cd</td></tr><tr><td id="c" colspan="2">abcdefghij</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('c').width, 100);
    expect(doc.boxOf('t').width, 100);
  });

  test('table sections and spacing', () {
    final doc = layoutHtml(
      '<table id="t" style="border-spacing:5px"><thead><tr><td id="h">a</td></tr></thead><tbody><tr><td id="b">b</td></tr></tbody></table>',
      css: 'td { padding: 0 }',
    );
    expect(doc.boxOf('h').y, 5);
    expect(doc.boxOf('b').y, 20);
    expect(doc.boxOf('t').width, 20);
  });

  test('a table with a width stretches its columns', () {
    final doc = layoutHtml(
      '<table id="t" style="width:200px"><tr><td id="a">ab</td><td id="b">ab</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('t').width, 200);
    expect(doc.boxOf('a').width, 100);
  });

  test('narrow tables wrap cell content down to min-content', () {
    final doc = layoutHtml(
      '<table id="t" style="width:60px"><tr><td id="a">aaaa bbbb</td><td id="b">cccc dddd</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('t').width, 80);
    expect(doc.boxOf('a').height, 20);
  });

  test('th is bold and centered through the user agent sheet', () {
    final doc = layoutHtml(
      '<table><tr><th id="h">ab</th></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('h').width, 20);
  });

  test('quirks mode resets what tables inherit, standards mode keeps it', () {
    const css = 'body { font-size: 20px; text-align: right }';
    const table = '<table><tr><td id="c">x</td></tr></table>';
    final standards = harness.layoutHtml('<!doctype html>$table', css: css);
    final quirks = harness.layoutHtml(table, css: css);
    expect(standards.styles.styleOf(standards.byId('c')).fontSize, 20);
    expect(quirks.styles.styleOf(quirks.byId('c')).fontSize, 16);
    expect(quirks.styles.styleOf(quirks.byId('c')).textAlign, Kw.start);
  });

  test('a row height sets the row, even with no cell content', () {
    final doc = layoutHtml(
      '<table><tr id="r" style="height:25px"><td></td></tr><tr><td id="c">x</td></tr></table>',
      css: reset,
    );
    final row = doc.layout.borderBoxInDocument(doc.byId('r'));
    expect(row.height, 25);
    expect(doc.layout.borderBoxInDocument(doc.byId('c')).top, 25);
  });

  test('rowspan cells push later cells over and grow the rows', () {
    final doc = layoutHtml(
      '<table><tr><td id="a" rowspan="2" style="height:40px">a</td><td id="b">b</td></tr>'
      '<tr><td id="c">c</td></tr></table>',
      css: reset,
    );
    final a = doc.layout.borderBoxInDocument(doc.byId('a'));
    final b = doc.layout.borderBoxInDocument(doc.byId('b'));
    final c = doc.layout.borderBoxInDocument(doc.byId('c'));
    expect(a.height, 40);
    expect(c.left, b.left);
    expect(c.top, greaterThan(b.top));
    expect(c.bottom, closeTo(a.bottom, 0.5));
  });

  test(
    'cell content is centered vertically by default and valign overrides',
    () {
      final doc = layoutHtml(
        '<table><tr><td style="height:60px">tall</td><td id="m">mid</td>'
        '<td id="t" valign="top">top</td></tr></table>',
        css: reset,
      );
      final middle = doc.layout.store.runs[doc.byId('m')]!.first;
      final top = doc.layout.store.runs[doc.byId('t')]!.first;
      expect(top.y, 0);
      expect(middle.y, greaterThan(15));
    },
  );

  test('percent columns take their share of the table', () {
    final doc = layoutHtml(
      '<table style="width:300px"><tr><td id="a" width="25%">a</td><td id="b">b</td></tr></table>',
      css: reset,
      width: 300,
    );
    expect(
      doc.layout.borderBoxInDocument(doc.byId('a')).width,
      closeTo(75, 0.5),
    );
  });

  test('table cells without a row element share an anonymous row', () {
    final doc = layoutHtml(
      '<div style="display:table;width:200px"><div id="a" style="display:table-cell">aa</div>'
      '<div id="b" style="display:table-cell;text-align:right">bb</div></div>',
      css: reset,
      width: 200,
    );
    final a = doc.layout.borderBoxInDocument(doc.byId('a'));
    final b = doc.layout.borderBoxInDocument(doc.byId('b'));
    expect(a.top, b.top);
    expect(b.left, greaterThan(a.left));
    expect(a.width + b.width, closeTo(200, 0.5));
  });

  test('percent columns give way when a wide one fills the table', () {
    final doc = layoutHtml(
      '<table id="t" style="width:400px;border-spacing:0"><tr>'
      '<td id="a" style="width:50%;padding:0"><div style="width:100px;height:5px"></div></td>'
      '<td id="b" style="width:50%;padding:0"><div style="width:300px;height:5px"></div></td>'
      '</tr></table>',
    );
    expect(doc.boxOf('b').width, 300);
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('a').width + doc.boxOf('b').width, 400);
  });

  test('a cell spanning rows shares what it adds among them by their '
      'heights, leaving rows of set height alone', () {
    final doc = layoutHtml(
      '<table style="border-spacing:0">'
      '<tr id="r1"><td style="padding:0"><div style="height:20px;width:5px"></div></td>'
      '<td rowspan="3" style="padding:0"><div style="height:300px;width:5px"></div></td></tr>'
      '<tr id="r2"><td style="padding:0"><div style="height:40px"></div></td></tr>'
      '<tr id="r3"><td style="padding:0"><div style="height:60px"></div></td></tr></table>'
      '<table style="border-spacing:0">'
      '<tr id="q1"><td style="padding:0"><div style="height:20px;width:5px"></div></td>'
      '<td rowspan="3" style="padding:0"><div style="height:300px;width:5px"></div></td></tr>'
      '<tr id="q2" style="height:40px"><td style="padding:0"></td></tr>'
      '<tr id="q3"><td style="padding:0"></td></tr></table>',
    );
    expect(doc.boxOf('r1').height, 50);
    expect(doc.boxOf('r2').height, 100);
    expect(doc.boxOf('r3').height, 150);
    expect(doc.boxOf('q1').height, 260);
    expect(doc.boxOf('q2').height, 40);
    expect(doc.boxOf('q3').height, 0);
  });

  test('a table width counts its padding and border, as in browsers', () {
    final doc = layoutHtml(
      '<div style="width:300px"><table id="a" style="width:100%;'
      'padding:0 10px;border:1px solid"><tr><td>x</td></tr></table></div>'
      '<table id="b" style="width:200px;padding:5px;border:2px solid">'
      '<tr><td>x</td></tr></table>',
    );
    expect(doc.boxOf('a').width, 300);
    expect(doc.boxOf('b').width, 200);
  });

  group('column widths as Chrome shares them', () {
    test('a fixed width does not raise the minimum of an empty cell between '
        'percentage columns', () {
      final doc = layoutHtml(
        '<table style="width:400px"><tr><td id="a" style="width:50%">a</td>'
        '<td id="b" style="width:2px"></td>'
        '<td id="c" style="width:50%">b</td></tr></table>',
        css: 'table { border-spacing: 0 } td { padding: 1px }',
      );
      expect(doc.boxOf('b').width, closeTo(2, 0.01));
      expect(doc.boxOf('a').width, closeTo(199, 0.01));
      expect(doc.boxOf('c').width, closeTo(199, 0.01));
    });

    test('room past every maximum goes to the auto columns', () {
      final doc = layoutHtml(
        '<table style="width:400px"><tr><td id="a" style="width:100px">a'
        '</td><td id="b">b</td></tr></table>',
        css: reset,
      );
      expect(doc.boxOf('a').width, closeTo(100, 0.01));
      expect(doc.boxOf('b').width, closeTo(300, 0.01));
    });

    test('a cell spanning percentage columns is shared by percentage', () {
      final doc = layoutHtml(
        '<table style="width:300px"><tr><td colspan="2">'
        '<span style="display:inline-block;width:300px"></span></td></tr>'
        '<tr><td id="a" style="width:50%">'
        '<span style="display:inline-block;width:100px"></span></td>'
        '<td id="b" style="width:50%">x</td></tr></table>',
        css: reset,
      );
      expect(doc.boxOf('a').width, closeTo(150, 0.01));
      expect(doc.boxOf('b').width, closeTo(150, 0.01));
    });
  });

  test('a cell spanning columns already holds the spacing between them', () {
    final doc = layoutHtml(
      '<div style="width:100px"><table id="t" style="width:100%">'
      '<tr><td id="h" colspan="3"><div style="width:300px;height:10px">'
      '</div></td></tr><tr><td id="a">x</td><td>x</td><td>x</td></tr>'
      '</table></div>',
      css: 'table { border-spacing: 2px } td { padding: 0 }',
    );
    expect(doc.boxOf('t').width, 304);
    expect(doc.boxOf('h').width, 300);
    expect(doc.boxOf('a').width, closeTo(296 / 3, 0.01));
  });

  test('a row spans its cells and the spacing between them, not the '
      'spacing at the table edges, as in Chrome', () {
    final doc = layoutHtml(
      '<table id="t" style="border-spacing:2px;border:0">'
      '<tr id="r"><td id="a" style="padding:0;width:20px;height:10px"></td>'
      '<td id="b" style="padding:0;width:30px;height:10px"></td></tr>'
      '</table>',
    );
    expect(doc.rect('t'), [0, 0, 56, 14]);
    expect(doc.rect('r'), [2, 2, 52, 10]);
    expect(doc.rect('a'), [2, 2, 20, 10]);
    expect(doc.rect('b'), [24, 2, 30, 10]);
  });
}
