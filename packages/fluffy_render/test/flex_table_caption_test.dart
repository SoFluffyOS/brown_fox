import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flex or grid item that is a table is its whole box, captions and all:
/// the height a container stretches or flexes it to holds its captions,
/// and the table's own box gets the rest, no less than its rows need; its
/// own `height` or `flex-basis` sizes the table below its captions. An
/// absolutely positioned table is not stretched between its insets (numbers
/// from headless Chrome, probes t1180 i..o, t1181 l..n, t1182, t1183 d..i).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> rect(String outer, String items, String id) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}b{display:block}'
      'table{border-spacing:0}td{padding:0}caption{height:20px}</style>'
      '<div style="$outer">$items</div>',
    );
    return doc.rect(id);
  }

  String table(String id, String style, {String caption = ''}) =>
      '<table id="$id" style="$style"><caption id="${id}c" style="$caption">'
      '</caption><tr><td><b style="width:20px;height:10px"></b></td></tr>'
      '</table>';

  test('a row stretches the table with its caption', () {
    final items =
        '${table('t1', '')}'
        '${table('t2', 'margin:5px', caption: 'caption-side:bottom')}';
    const row = 'display:flex;width:300px;height:100px';
    expect(rect(row, items, 't1'), [0, 0, 20, 100]);
    expect(rect(row, items, 't2'), [25, 5, 20, 90]);
    expect(rect(row, items, 't2c'), [25, 75, 20, 20]);
    // The table keeps the height its rows need under the caption.
    expect(
      rect('display:flex;width:300px;height:20px', table('t', ''), 't'),
      [0, 0, 20, 30],
    );
  });

  test('down a column, its height sizes the box below the caption', () {
    final items =
        '${table('t1', 'height:50px')}'
        '<div id="n1" style="height:10px"></div>'
        '${table('t2', 'flex:0 0 30px')}'
        '<div id="n2" style="height:10px"></div>'
        '${table('t3', 'flex:1')}';
    const column =
        'display:flex;flex-direction:column;width:300px;height:200px';
    expect(rect(column, items, 't1')[3], 70);
    expect(rect(column, items, 'n1')[1], 70);
    expect(rect(column, items, 't2'), [0, 80, 300, 50]);
    expect(rect(column, items, 'n2')[1], 130);
    // Flexed into what is left, 60, captions included.
    expect(rect(column, items, 't3'), [0, 140, 300, 60]);
  });

  test('a grid stretches it too; insets do not', () {
    expect(
      rect(
        'display:grid;grid-template-columns:100px;height:100px',
        table('t', ''),
        't',
      ),
      [0, 0, 100, 100],
    );
    expect(
      rect(
        'position:relative;width:300px;height:100px',
        table('t', 'position:absolute;top:0;bottom:0'),
        't',
      ),
      [0, 0, 20, 30],
    );
  });
}
