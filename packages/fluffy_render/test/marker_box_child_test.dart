import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A flex, grid or table box that gives a list item its first baseline
// moves down under a tall outside marker as a block does, by how far the
// marker reaches above the box's first baseline, as Chrome places it. In
// 16px/20px Ahem a line's baseline is 15 down, and a 40px marker reaches
// 22 above it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String item) => layoutHtml(
    '<!DOCTYPE html><ul><li id="li">$item</li></ul>',
    css:
        'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
        'font: 16px/20px Ahem } li::marker { font-size: 40px }',
  );

  test('a flex or grid box moves down under the marker', () {
    final flex = layout('<div id="t" style="display:flex">x</div>');
    expect(flex.boxOf('t').y, 7);
    expect(flex.boxOf('li').height, 27);
    final grid = layout('<div id="t" style="display:grid">x</div>');
    expect(grid.boxOf('t').y, 7);
  });

  test('a table moves down by its first row baseline', () {
    final doc = layout(
      '<table id="t" style="border-spacing:0"><tr>'
      '<td style="padding:0">x</td></tr></table>',
    );
    expect(doc.boxOf('t').y, 7);
  });
}
