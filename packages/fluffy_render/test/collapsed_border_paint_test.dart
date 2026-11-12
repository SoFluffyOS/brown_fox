import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table whose borders collapse paints each border that wins a grid line
// whole, centred on the line, one cell side long, as Chrome paints it: the
// table's own border is only its outer edges, edge by edge, and at a corner
// the edge no crossing edge beats runs through. Cells 20px square, no
// padding; the pixels were read from Chrome shots of the same tables.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String table) {
    final doc = layoutHtml(
      '<!DOCTYPE html>$table',
      css:
          'body { margin: 0 } table { border-collapse: collapse; '
          'font: 10px/10px Ahem; color: transparent } '
          'td { padding: 0; width: 20px; height: 20px }',
      width: 100,
      height: 60,
    );
    return renderPixels(doc, width: 100, height: 60);
  }

  const red = 0xFFFF0000;
  const green = 0xFF00AA00;
  const blue = 0xFF0000FF;
  const black = 0xFF000000;
  const white = 0xFFFFFFFF;

  test('the table border is drawn edge by edge', () async {
    final px = await render(
      '<table style="border:4px solid #000"><tr>'
      '<td style="border:8px solid #f00">a</td><td>b</td></tr></table>',
    );
    // Over the first cell its 8px red, over the second the table's 4px
    // black, both centred on the line at y 4.
    expect(px.at(18, 1), red);
    expect(px.at(45, 1), white);
    expect(px.at(45, 3), black);
  });

  test('a double border is drawn in thirds of its whole width', () async {
    final px = await render(
      '<table><tr><td style="border:12px double #0a0">a</td></tr></table>',
    );
    expect(px.at(22, 2), green);
    expect(px.at(22, 5), white);
    expect(px.at(22, 10), green);
    expect(px.at(5, 22), white);
  });

  test('the wider edge runs through the corner', () async {
    final px = await render(
      '<table><tr><td style="border:10px solid #f00">a</td>'
      '<td style="border:10px solid #00f;border-left-width:24px">b</td>'
      '</tr></table>',
    );
    // The 24px line between the cells, x 30 to 54, reaches the table's top.
    expect(px.at(28, 2), red);
    expect(px.at(35, 2), blue);
    expect(px.at(35, 7), blue);
  });

  test('a hidden cell has no table border beside it', () async {
    final px = await render(
      '<table style="border:2px solid #000"><tr>'
      '<td style="border:2px solid #f00">a</td>'
      '<td style="border:2px hidden">b</td></tr></table>',
    );
    expect(px.at(10, 0), red);
    expect(px.at(35, 0), white);
  });
}
