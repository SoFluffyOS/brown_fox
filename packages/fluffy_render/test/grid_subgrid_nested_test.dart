import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The items of a subgrid inside a subgrid size the columns of the grid the
// outer one spans, the nested subgrid's padding added at its edge columns,
// as Chrome sizes them (probe page t1220 f / o).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a nested subgrid\'s items size the outer grid\'s columns', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div style="float:left"><div style="display:grid;'
      'grid-template-columns:auto auto auto">'
      '<div style="grid-column:span 3;display:grid;'
      'grid-template-columns:subgrid">'
      '<div style="grid-column:span 2;display:grid;'
      'grid-template-columns:subgrid;padding:0 5px">'
      '<div id="p">XXXX</div><div id="q">X</div></div>'
      '<div id="c">XX</div></div>'
      '<div id="r">X</div><div id="s">X</div><div id="t">X</div>'
      '</div></div>',
    );
    expect(page.boxOf('p').x, 5);
    expect(page.boxOf('p').width, 40);
    expect(page.boxOf('q').x, 45);
    expect(page.boxOf('q').width, 10);
    expect(page.boxOf('c').x, 60);
    expect(page.boxOf('c').width, 20);
    expect(page.boxOf('s').x, 45);
    expect(page.boxOf('s').width, 15);
    expect(page.boxOf('t').x, 60);
  });
}
