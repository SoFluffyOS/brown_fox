import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Table parts that stand where CSS 2 (17.2.1) wants a parent or a child
// they lack get anonymous ones: a row or cells straight in a block stand in
// an anonymous table sized to its content, cells side by side; what a row
// holds that is not a cell stands in one anonymous cell (numbers from
// headless Chrome; troyhunt.com's footer is a table row of blocks straight
// in the body).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> rect(String body, String id, {double width = 1280}) {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      '.r{display:table-row}.c{display:table-cell}'
      'b{display:block;height:10px}</style><body>$body</body>',
      width: width,
    );
    return doc.rect(id);
  }

  test('a row of blocks is one anonymous cell, as tall as they are', () {
    const row =
        '<div id="row" class="r" style="height:1px">'
        '<b id="a" style="width:30px;height:30px"></b>'
        '<b id="b" style="width:50px"></b></div><b id="after"></b>';
    expect(rect(row, 'row'), [0, 0, 50, 40]);
    expect(rect(row, 'b'), [0, 30, 50, 10]);
    expect(rect(row, 'after')[1], 40);
  });

  test('the anonymous cell of a row in a table keeps its margins', () {
    const table =
        '<div style="display:table;border-spacing:4px">'
        '<div id="row" class="r"><p id="p1" style="margin:5px;height:20px;'
        'width:16px"></p><p id="p2" style="height:20px;width:26px"></p>'
        '</div></div>';
    expect(rect(table, 'row'), [4, 4, 26, 77]);
    expect(rect(table, 'p1'), [9, 9, 16, 20]);
    expect(rect(table, 'p2'), [4, 45, 26, 20]);
  });

  test('a lone cell is as wide as what it holds', () {
    const cell = '<div id="c" class="c"><b style="width:40px"></b></div>';
    expect(rect(cell, 'c'), [0, 0, 40, 10]);
  });

  test('cells in a block stand side by side in one row', () {
    const cells =
        '<div id="c2" class="c"><b style="width:8px"></b></div> '
        '<div id="c3" class="c"><b style="width:36px"></b></div>'
        '<div id="c4" class="c" style="width:100px"><b style="width:10px">'
        '</b></div><b id="after"></b>';
    expect(rect(cells, 'c2'), [0, 0, 8, 10]);
    expect(rect(cells, 'c3'), [8, 0, 36, 10]);
    expect(rect(cells, 'c4'), [44, 0, 100, 10]);
    expect(rect(cells, 'after')[1], 10);
  });

  test('rows in a block share their columns', () {
    const rows =
        '<div id="r2" class="r"><div id="c5" class="c"><b style="width:40px">'
        '</b></div></div><div id="r3" class="r"><div id="c6" class="c">'
        '<b style="width:40px;height:20px"></b></div><div id="c7" class="c">'
        '<b style="width:8px"></b></div></div>';
    expect(rect(rows, 'r2'), [0, 0, 48, 10]);
    expect(rect(rows, 'r3'), [0, 10, 48, 20]);
    expect(rect(rows, 'c7'), [40, 10, 8, 20]);
  });

  test('the anonymous table takes the border spacing its parent has', () {
    const spaced =
        '<div id="t" style="border-spacing:3px"><div id="c8" class="c">'
        '<b style="width:20px"></b></div><div id="c9" class="c" '
        'style="padding:2px;border:1px solid"><b style="width:20px"></b>'
        '</div></div>';
    expect(rect(spaced, 't'), [0, 0, 1280, 22]);
    expect(rect(spaced, 'c8'), [3, 3, 20, 16]);
    expect(rect(spaced, 'c9'), [26, 3, 26, 16]);
  });

  test('a cell takes no margins and the margins around it stay apart', () {
    const margins =
        '<div style="margin-bottom:10px;height:5px"></div>'
        '<div id="c" class="c" style="margin:20px"><b style="width:20px">'
        '</b></div><div id="after" style="margin-top:7px;height:5px"></div>';
    expect(rect(margins, 'c'), [0, 15, 20, 10]);
    expect(rect(margins, 'after')[1], 32);
  });

  test('cells wider together than their block overflow it', () {
    const wide =
        '<div style="width:100px"><div id="c11" class="c">'
        '<b style="width:80px"></b></div><div id="c12" class="c">'
        '<b style="width:80px"></b></div></div>';
    expect(rect(wide, 'c11'), [0, 0, 80, 10]);
    expect(rect(wide, 'c12'), [80, 0, 80, 10]);
  });

  test('a positioned row is a block', () {
    const positioned =
        '<div style="position:relative"><div id="ab" class="r" '
        'style="position:absolute;top:0;left:0;padding:5px;height:40px">'
        '<b style="width:20px"></b></div></div>';
    expect(rect(positioned, 'ab'), [0, 0, 30, 50]);
  });

  test('a form control set as a cell stands in its line', () {
    const field =
        '<div style="width:300px"><input id="i" style="display:table-cell;'
        'width:100%;box-sizing:border-box"></div>';
    expect(rect(field, 'i')[2], 300);
  });
}
