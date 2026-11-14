import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A row is held to its height by a fixed height on the row or on one of its
// cells, unless a percentage height is set there too. The height a row-
// spanning cell needs goes to the rows below its first where another
// spanning cell starts, then to the rows not held, then to every row with a
// height, in proportion to their heights, shorter spans first; what a taller
// table leaves goes to the rows not held (numbers from headless Chrome,
// probe pages t1232 h / j, t1236 e / m, t1237 d, t1238 a / g / h / i and
// t1240).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = '<div style="height:10px"></div>';

  List<double> heights(String table, List<String> ids) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<style>td { padding: 0 }</style>'
      '<table style="border-spacing:0$table</table></body>',
    );
    return [for (final id in ids) doc.boxOf(id).height];
  }

  test('a fixed cell height holds its row against a spanning cell', () {
    expect(
      heights(
        '"><tr id="a"><td rowspan="2"><div style="height:100px"></div></td>'
        '<td style="height:30px">$block</td></tr>'
        '<tr id="b"><td>$block</td></tr>',
        ['a', 'b'],
      ),
      [30, 70],
    );
    expect(
      heights(
        '"><tr id="a"><td rowspan="3"><div style="height:120px"></div></td>'
        '<td style="height:20px">$block</td></tr>'
        '<tr id="b"><td>$block</td></tr>'
        '<tr id="c"><td style="height:20px">$block</td></tr>',
        ['a', 'b', 'c'],
      ),
      [20, 80, 20],
    );
  });

  test('rows all held share a spanning cell by their heights', () {
    expect(
      heights(
        '"><tr id="a" style="height:20px">'
        '<td rowspan="2"><div style="height:120px"></div></td>'
        '<td>$block</td></tr>'
        '<tr id="b" style="height:40px"><td>$block</td></tr>',
        ['a', 'b'],
      ),
      [40, 80],
    );
    expect(
      heights(
        '"><tr id="a" style="height:20px">'
        '<td rowspan="3"><div style="height:120px"></div></td>'
        '<td>$block</td></tr><tr id="b"></tr>'
        '<tr id="c" style="height:20px"><td>$block</td></tr>',
        ['a', 'b', 'c'],
      ),
      [60, 0, 60],
    );
  });

  test('a row where another spanning cell starts grows first', () {
    expect(
      heights(
        '"><tr id="a"><td rowspan="2"><div style="height:100px"></div></td>'
        '<td>$block</td></tr>'
        '<tr id="b"><td rowspan="2"><div style="height:30px"></div></td></tr>'
        '<tr id="c"><td>$block</td></tr>',
        ['a', 'b', 'c'],
      ),
      [10, 90, 10],
    );
    // The shorter span grows the rows first.
    expect(
      heights(
        '"><tr id="a"><td rowspan="3"><div style="height:150px"></div></td>'
        '<td>$block</td></tr>'
        '<tr id="b"><td rowspan="2"><div style="height:30px"></div></td></tr>'
        '<tr id="c"><td>$block</td></tr>',
        ['a', 'b', 'c'],
      ),
      [10, 110, 30],
    );
    expect(
      heights(
        '"><tr id="a" style="height:20px">'
        '<td rowspan="2"><div style="height:100px"></div></td>'
        '<td>$block</td></tr>'
        '<tr id="b" style="height:20px">'
        '<td rowspan="2"><div style="height:30px"></div></td></tr>'
        '<tr id="c" style="height:20px"><td>$block</td></tr>',
        ['a', 'b', 'c'],
      ),
      [20, 80, 20],
    );
  });

  test('a percentage cell height leaves its row free', () {
    expect(
      heights(
        '"><tr id="a" style="height:20px">'
        '<td rowspan="2"><div style="height:120px"></div></td>'
        '<td>$block</td></tr>'
        '<tr id="b" style="height:40px"><td style="height:10%">$block</td>'
        '</tr>',
        ['a', 'b'],
      ),
      [20, 100],
    );
  });

  test('a fixed cell height holds its row in a taller table', () {
    expect(
      heights(
        ';height:200px"><tr id="a"><td style="height:30px">$block</td>'
        '<td>$block</td></tr><tr id="b"><td>$block</td><td>$block</td></tr>',
        ['a', 'b'],
      ),
      [30, 170],
    );
    expect(
      heights(
        ';height:200px"><tr id="a" style="height:50px"><td>$block</td></tr>'
        '<tr id="b"><td style="height:40px">$block</td></tr>'
        '<tr id="c"><td>$block</td></tr>',
        ['a', 'b', 'c'],
      ),
      [50, 40, 110],
    );
  });
}
