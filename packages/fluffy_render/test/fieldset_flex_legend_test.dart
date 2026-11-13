import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A fieldset laid out as a flex or grid container still shows its legend
// in its top border, and its other children are the items of the box
// below it, as Chrome lays it out (probe t1085): the legend is no item,
// its room comes out of a set height, and a fieldset as wide as its
// content is at least as wide as the legend. Ahem at 10px: "Leg" is 30px
// wide and 10px tall, which over a 4px border takes 6px more.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const box = 'margin:0;padding:0;border:4px solid';
  const item = 'width:20px;height:20px';

  test('a flex fieldset keeps its legend out of its items', () {
    final page = layoutHtml(
      '<fieldset id="f" style="display:flex;$box">'
      '<legend id="l" style="padding:0">Leg</legend>'
      '<div id="a" style="$item"></div><div id="b" style="$item"></div>'
      '</fieldset>',
    );
    final f = page.boxOf('f');
    final legend = page.boxOf('l');
    expect((legend.x - f.x, legend.y - f.y), (4, 0));
    final a = page.boxOf('a');
    final b = page.boxOf('b');
    expect((a.x - f.x, a.y - f.y), (4, 10));
    expect((b.x - f.x, b.y - f.y), (24, 10));
    expect(f.height, 34);
  });

  test('a grid fieldset takes the legend room out of its height', () {
    final page = layoutHtml(
      '<fieldset id="f" style="display:grid;height:50px;'
      'align-content:end;$box"><div id="a" style="$item"></div>'
      '<legend id="l" style="padding:0">Leg</legend></fieldset>',
    );
    final f = page.boxOf('f');
    expect(page.boxOf('l').y - f.y, 0);
    expect(page.boxOf('a').y - f.y, 34);
    expect(f.height, 58);
  });

  test('an inline-flex fieldset is as wide as its legend', () {
    final page = layoutHtml(
      '<fieldset id="f" style="display:inline-flex;$box">'
      '<legend style="padding:0">Legend</legend>'
      '<div style="$item"></div></fieldset>',
    );
    expect(page.boxOf('f').width, 68);
  });
}
