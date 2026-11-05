import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table's caption stands outside its border and padding, above it or,
// with caption-side: bottom, below it, as wide as the table's border box;
// the table's box holds both, and its height is the height of the part
// below the caption (numbers from headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> rect(String table, String id) {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      'b{display:block;height:10px}'
      'table{border:5px solid;padding:7px;border-spacing:2px;margin:3px}'
      '</style><body>$table</body>',
    );
    return doc.rect(id);
  }

  const above =
      '<table id="t"><caption id="c"><b id="cb" style="width:30px"></b>'
      '</caption><tr><td id="d"><b style="width:50px"></b></td></tr></table>';

  test('a caption stands above the border, as wide as the table', () {
    expect(rect(above, 't'), [3, 3, 80, 50]);
    expect(rect(above, 'c'), [3, 3, 80, 10]);
    expect(rect(above, 'cb'), [28, 3, 30, 10]);
    expect(rect(above, 'd'), [17, 27, 52, 12]);
  });

  test('caption-side: bottom puts it below, and it may widen the table', () {
    const below =
        '<table id="t"><caption id="c" style="caption-side:bottom;'
        'margin:4px;padding:1px"><b style="width:300px"></b></caption>'
        '<tr><td id="d"><b style="width:50px"></b></td></tr></table>';
    expect(rect(below, 't'), [3, 3, 310, 60]);
    expect(rect(below, 'c'), [7, 47, 302, 12]);
    expect(rect(below, 'd'), [17, 17, 282, 12]);
  });

  test('the height of the table leaves the caption out', () {
    const tall =
        '<table id="t" style="height:100px"><caption id="c">'
        '<b style="width:30px;height:20px"></b></caption><tr><td id="d">'
        '<b style="width:50px"></b></td></tr></table>';
    expect(rect(tall, 't'), [3, 3, 80, 120]);
    expect(rect(tall, 'd'), [17, 37, 52, 72]);
  });

  test('a table whose borders collapse has no padding', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/20px Ahem">'
      '<table id="t" style="border-collapse:collapse;border:3px solid;'
      'padding:7px"><tr><td id="d" style="border:1px solid">a</td></tr>'
      '</table>',
    );
    final table = doc.rect('t');
    final cell = doc.rect('d');
    expect(cell[0] - table[0], 1.5);
    expect(cell[1] - table[1], 1.5);
  });

  // Min-content widths come in layout units, a 64th of a pixel, so the
  // rects below are rounded.
  test('a long caption wraps to the grid: only its min-content widens', () {
    // Ahem: 16px a letter; the cell holds one word of 2 letters, the
    // caption words of 3, so the table is the caption's longest word wide.
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      'table{border:0;border-spacing:0}td{padding:0}</style><body>'
      '<table id="t"><caption id="c">aaa bbb ccc ddd</caption>'
      '<tr><td>xx</td></tr></table>',
    );
    expect(doc.rect('t').map((edge) => edge.roundToDouble()), [0, 0, 48, 100]);
    expect(doc.rect('c').map((edge) => edge.roundToDouble()), [0, 0, 48, 80]);
  });

  test('display: table-caption makes a caption of any box', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      '.t{display:table;border:1px solid}.c{display:table-caption;'
      'caption-side:bottom}</style><body>'
      '<div class="t" id="t"><div id="a" style="width:32px;height:5px">'
      '</div><div class="c" id="c">aaa bbb</div></div>',
    );
    expect(doc.rect('t').map((edge) => edge.roundToDouble()), [0, 0, 48, 47]);
    expect(doc.rect('a').map((edge) => edge.roundToDouble()), [1, 1, 32, 5]);
    expect(doc.rect('c').map((edge) => edge.roundToDouble()), [0, 7, 48, 40]);
  });
}
