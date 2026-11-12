import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The border attribute of a table draws an outset border round it and an
// inset one round each cell in the colour around it, shaded from that
// colour as Chrome shades it (black: 0xa8a8a8 light, 0x545454 dark), not
// from gray; a border colour set on the table reaches its cells through
// the rows. The table's 1px border runs round 0..60, the cell's from 3.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String attrs) {
    final doc = layoutHtml(
      '<!DOCTYPE html><table border=1 $attrs><tr><td style="width:40px;'
      'height:20px;padding:0"></td></tr></table>',
      css: 'body { margin: 0 }',
      width: 100,
      height: 60,
    );
    return renderPixels(doc, width: 100, height: 60);
  }

  test('a table border attribute draws in the text colour', () async {
    final px = await render('');
    expect(px.at(10, 0), 0xFFA8A8A8);
    expect(px.at(10, 3), 0xFF545454);
  });

  test('the cells take a border colour set on the table', () async {
    final px = await render('style="border-color:#00ff00"');
    expect(px.at(10, 3) & 0xFFFF00FF, 0xFF000000);
    expect(px.at(10, 3) >> 8 & 0xFF, greaterThan(0x40));
  });
}
