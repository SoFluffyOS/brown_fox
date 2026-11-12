import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The background of a table row or row group shows under its cells only,
// not in the border spacing between them, as Chrome paints it. Cells
// 20px square, 10px apart, from x 10, y 10: the first spans x 10-30, the
// gap 30-40, the second 40-60.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String rows) {
    final doc = layoutHtml(
      '<!DOCTYPE html><table>$rows</table>',
      css:
          'body { margin: 0 } table { border-spacing: 10px; '
          'font: 20px/20px Ahem; color: transparent } td { padding: 0 }',
      width: 100,
      height: 100,
    );
    return renderPixels(doc, width: 100, height: 100);
  }

  const green = 0xFF00FF00;
  const blue = 0xFF0000FF;
  const white = 0xFFFFFFFF;

  test('a row background stays under its cells', () async {
    final px = await render(
      '<tr style="background:#0f0"><td>a</td><td>b</td></tr>',
    );
    expect(px.at(20, 20), green);
    expect(px.at(50, 20), green);
    expect(px.at(35, 20), white);
  });

  test(
    'a row group background shows under its cells, the row over it',
    () async {
      final px = await render(
        '<tbody style="background:#00f"><tr><td>a</td><td>b</td></tr>'
        '<tr style="background:#0f0"><td>c</td><td>d</td></tr></tbody>',
      );
      expect(px.at(20, 20), blue);
      expect(px.at(35, 20), white);
      expect(px.at(20, 35), white);
      expect(px.at(20, 50), green);
    },
  );
}
