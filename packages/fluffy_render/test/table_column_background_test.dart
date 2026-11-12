import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The backgrounds of a table's column groups and columns show under their
// cells, the group's first, then the column's, then the row's over them,
// never in the border spacing, as Chrome paints them. Cells 20px square,
// 10px apart, from x 10, y 10: columns at x 10-30, 40-60 and 70-90.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String inner) {
    final doc = layoutHtml(
      '<!DOCTYPE html><table>$inner</table>',
      css:
          'body { margin: 0 } table { border-spacing: 10px; '
          'font: 20px/20px Ahem; color: transparent } td { padding: 0 }',
      width: 120,
      height: 100,
    );
    return renderPixels(doc, width: 120, height: 100);
  }

  const red = 0xFFFF0000;
  const green = 0xFF00FF00;
  const blue = 0xFF0000FF;
  const white = 0xFFFFFFFF;

  test('a column and a column group paint under their cells', () async {
    final px = await render(
      '<col style="background:#00f">'
      '<colgroup style="background:#f00"><col><col style="background:#0f0">'
      '</colgroup>'
      '<tr><td>a</td><td>b</td><td>c</td></tr>'
      '<tr><td>d</td><td>e</td><td>f</td></tr>',
    );
    expect(px.at(20, 20), blue);
    expect(px.at(50, 20), red);
    expect(px.at(80, 20), green);
    expect(px.at(80, 50), green);
    expect(px.at(35, 20), white);
    expect(px.at(65, 45), white);
  });

  test('a row background covers its columns', () async {
    final px = await render(
      '<col style="background:#00f"><col style="background:#f00">'
      '<tr style="background:#0f0"><td>a</td><td>b</td></tr>'
      '<tr><td>c</td><td>d</td></tr>',
    );
    expect(px.at(20, 20), green);
    expect(px.at(20, 50), blue);
    expect(px.at(50, 50), red);
  });
}
