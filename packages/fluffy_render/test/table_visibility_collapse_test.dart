import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Rows and columns set to visibility: collapse take no room, as Chrome lays
// them out: a collapsed row is 0 tall and a collapsed column 0 wide, neither
// with spacing of its own. Cells 10px a letter, rows 20px, spacing 2px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><table id="t">$inner</table>',
    css:
        'body { margin: 0 } table { border-spacing: 2px; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  test('a collapsed row is 0 tall and takes no spacing', () {
    final doc = layout(
      '<tr><td id="a">a</td></tr>'
      '<tr id="r" style="visibility:collapse"><td id="b">bbbbb</td></tr>'
      '<tr><td id="c">c</td></tr>',
    );
    expect(doc.boxOf('r').y, 22);
    expect(doc.boxOf('r').height, 0);
    expect(doc.boxOf('b').height, 0);
    expect(doc.boxOf('c').y, 24);
    expect(doc.boxOf('t').height, 46);
    // Its cells still size the column.
    expect(doc.boxOf('a').width, 50);
  });

  test('a collapsed row group keeps the spacing between groups', () {
    final doc = layout(
      '<tbody style="visibility:collapse"><tr><td id="a">a</td></tr></tbody>'
      '<tbody><tr><td id="b">b</td></tr></tbody>',
    );
    expect(doc.boxOf('a').height, 0);
    expect(doc.boxOf('b').y, 4);
    expect(doc.boxOf('t').height, 26);
  });

  test('a cell spanning a collapsed row leaves it out', () {
    final doc = layout(
      '<tr><td id="s" rowspan="2">s</td><td>a</td></tr>'
      '<tr style="visibility:collapse"><td>b</td></tr>'
      '<tr><td>c</td><td id="d">d</td></tr>',
    );
    expect(doc.boxOf('s').height, 20);
    expect(doc.boxOf('d').y, 24);
  });

  test('a collapsed column is 0 wide and takes no spacing', () {
    final doc = layout(
      '<col><col style="visibility:collapse"><col>'
      '<tr><td id="a">aa</td><td id="b">bbb</td><td id="c">c</td></tr>',
    );
    expect(doc.boxOf('a').width, 20);
    expect(doc.boxOf('b').x, 22);
    expect(doc.boxOf('b').width, 0);
    expect(doc.boxOf('c').x, 24);
    expect(doc.boxOf('t').width, 36);
  });

  test('a cell spanning a collapsed column keeps the share of the others', () {
    // Measured over both columns, 19 each, then the collapsed one dropped.
    final doc = layout(
      '<col><col style="visibility:collapse">'
      '<tr><td id="s" colspan="2">ssss</td></tr>'
      '<tr><td id="p">p</td><td id="q">q</td></tr>',
    );
    expect(doc.boxOf('s').width, 19);
    expect(doc.boxOf('p').width, 19);
    expect(doc.boxOf('q').width, 0);
    expect(doc.boxOf('t').width, 23);
  });

  test('a cell over a collapsed column sizes its row at its full width', () {
    // Measured 72 wide its text takes one line and the row 20; laid out at
    // the 10 left, the text wraps and overflows the cell.
    final doc = layout(
      '<col><col style="visibility:collapse">'
      '<tr><td id="s" colspan="2"><div id="in">ss ss</div></td></tr>'
      '<tr><td>p</td><td>qqqqqq</td></tr>',
    );
    expect(doc.boxOf('s').width, 10);
    expect(doc.boxOf('s').height, 20);
    expect(doc.boxOf('in').height, 40);
  });

  test('a cell in a collapsed column takes its row height', () {
    final doc = layout(
      '<col><col style="visibility:collapse">'
      '<tr><td id="a">a</td><td id="b">bb bb bb</td></tr>',
    );
    expect(doc.boxOf('a').height, 20);
    expect(doc.boxOf('b').height, 20);
    expect(doc.boxOf('t').height, 24);
  });
}
