import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A line beside floats may end between an inline-block and the word or the
/// inline-block after it, as Chrome ends it, so a float met on the next line
/// stands there (checked with tool/line_probe.sh, page floatlate).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 'font:10px/10px Ahem';

  String box(String id, int width) =>
      '<span id="$id" style="display:inline-block;width:${width}px;'
      'height:20px"></span>';

  test('a float too wide for the line after an inline-block stands below '
      'the line, and the line is aligned in the room left of the float '
      'above', () {
    final page = layoutHtml(
      '<div style="width:500px;$font">'
      '<div style="height:10px"><div style="float:right;width:180px;'
      'height:20px"></div></div>'
      '<div style="text-align:right">${box('b', 300)}'
      '<div id="f" style="float:right;width:250px;height:30px"></div>'
      'tail</div></div>',
    );
    final b = page.boxOf('b');
    final f = page.boxOf('f');
    expect(b.x, 20);
    expect(f.y, greaterThan(b.y));
    expect(f.x, 250);
  });

  test('a float met on the line after one that ends between two '
      'inline-blocks stands on that line', () {
    final page = layoutHtml(
      '<div style="width:500px;$font">'
      '<div style="float:left;width:120px;height:50px"></div>'
      '${box('a', 200)}${box('b', 200)}xx'
      '<div id="f" style="float:right;width:120px;height:30px"></div>'
      ' yy</div>',
    );
    final a = page.boxOf('a');
    final b = page.boxOf('b');
    expect(b.y, greaterThan(a.y));
    expect(page.boxOf('f').y, b.y);
  });
}
