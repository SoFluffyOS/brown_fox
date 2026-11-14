import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A subgrid lays its items on the tracks its area spans in its grid: the
// edge tracks less its own margin, border and padding, the grid's gap
// between them unless it sets its own, when each track takes half the
// difference; its items size those tracks with the grid's own items, as
// Chrome lays them out (probe pages t1207, t1210).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a column subgrid takes its grid\'s columns and gap', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:100px 1fr 80px;gap:10px 20px">'
      '<div style="grid-column:1/-1;display:grid;'
      'grid-template-columns:subgrid;padding:5px;border:2px solid">'
      '<div id="a" style="height:10px"></div>'
      '<div id="b" style="height:10px"></div>'
      '<div id="c" style="height:10px"></div>'
      '<div id="d" style="height:10px"></div></div></div>'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:100px 100px 100px;column-gap:10px">'
      '<div style="grid-column:2/4;display:grid;'
      'grid-template-columns:subgrid;column-gap:0">'
      '<div id="e" style="height:10px"></div>'
      '<div id="f" style="height:10px"></div></div></div>',
    );
    expect(page.boxOf('a').x, 7);
    expect(page.boxOf('a').width, 93);
    expect(page.boxOf('b').x, 120);
    expect(page.boxOf('b').width, 180);
    expect(page.boxOf('c').x, 320);
    expect(page.boxOf('c').width, 73);
    // Its rows are its own, with its own row gap: none.
    expect(page.boxOf('d').x, 7);
    expect(page.boxOf('d').y, page.boxOf('a').y + 10);
    expect(page.boxOf('e').x, 110);
    expect(page.boxOf('e').width, 105);
    expect(page.boxOf('f').x, 215);
    expect(page.boxOf('f').width, 105);
  });

  test('its items size the columns it spans', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div style="float:left"><div style="display:grid;'
      'grid-template-columns:auto auto">'
      '<div style="grid-column:span 2;display:grid;'
      'grid-template-columns:subgrid">'
      '<div id="p">XXXX</div><div id="q">X</div></div>'
      '<div id="r">XX</div><div id="s">XXX</div></div></div>',
    );
    expect(page.boxOf('p').width, 40);
    expect(page.boxOf('q').x, 40);
    expect(page.boxOf('q').width, 30);
    expect(page.boxOf('s').x, 40);
  });

  test('row subgrids line their parts up across cards', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div style="display:grid;width:300px;'
      'grid-template-columns:1fr 1fr 1fr;gap:10px">'
      '<div style="grid-row:span 3;display:grid;grid-template-rows:subgrid">'
      '<div id="a1">X</div><div id="a2">X<br>X<br>X</div>'
      '<div id="a3">X</div></div>'
      '<div style="grid-row:span 3;display:grid;grid-template-rows:subgrid">'
      '<div id="b1">X<br>X</div><div id="b2">X</div>'
      '<div id="b3">X<br>X<br>X<br>X</div></div></div>',
    );
    expect(page.boxOf('a1').y, 0);
    expect(page.boxOf('a1').height, 20);
    expect(page.boxOf('a2').y, 30);
    expect(page.boxOf('a2').height, 30);
    expect(page.boxOf('a3').y, 70);
    expect(page.boxOf('a3').height, 40);
    expect(page.boxOf('b2').y, 30);
    expect(page.boxOf('b3').y, 70);
  });

  test('a row subgrid\'s edges and own gap', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div style="display:grid;width:300px;'
      'grid-template-columns:1fr 1fr;gap:10px">'
      '<div id="card" style="grid-row:span 2;display:grid;'
      'grid-template-rows:subgrid;row-gap:0;border:3px solid;padding:4px">'
      '<div id="a1">X</div><div id="a2">X</div></div>'
      '<div style="grid-row:span 2;display:grid;'
      'grid-template-rows:subgrid;border:3px solid;padding:4px">'
      '<div id="b1">X<br>X<br>X<br>X</div><div id="b2">X</div></div></div>',
    );
    // Rows 47 and 17: the tallest part with the card's edge of 7.
    expect(page.boxOf('b1').y, 7);
    expect(page.boxOf('b1').height, 40);
    expect(page.boxOf('b2').y, 57);
    expect(page.boxOf('b2').height, 10);
    // No gap of its own: each part takes half the grid's gap.
    expect(page.boxOf('a1').y, 7);
    expect(page.boxOf('a1').height, 45);
    expect(page.boxOf('a2').y, 52);
    expect(page.boxOf('a2').height, 15);
    expect(page.boxOf('card').height, 74);
  });
}
