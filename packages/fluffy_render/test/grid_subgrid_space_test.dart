import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A subgrid's tracks stand where its grid's do, the space content
// distribution puts between them included, and the grid's rows re-sized for
// its min-height or max-height read the subgrid's items row by row, as Chrome
// lays them out (probe page t1220 h / i / k / l).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a subgrid keeps its grid\'s distributed space', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:50px 50px 50px;justify-content:space-between">'
      '<div style="grid-column:1/-1;display:grid;'
      'grid-template-columns:subgrid">'
      '<div id="a" style="height:10px"></div>'
      '<div id="b" style="height:10px"></div>'
      '<div id="c" style="height:10px"></div></div></div>'
      '<div id="g" style="display:grid;width:400px;height:100px;'
      'grid-template-columns:100px;grid-template-rows:20px 20px;'
      'align-content:space-around">'
      '<div id="s" style="grid-row:span 2;display:grid;'
      'grid-template-rows:subgrid">'
      '<div id="r1"></div><div id="r2"></div></div></div>',
    );
    expect(page.boxOf('a').x, 0);
    expect(page.boxOf('b').x, 175);
    expect(page.boxOf('b').width, 50);
    expect(page.boxOf('c').x, 350);
    final top = page.boxOf('g').y;
    expect(page.boxOf('s').y - top, 15);
    expect(page.boxOf('s').height, 70);
    expect(page.boxOf('r1').y - top, 15);
    expect(page.boxOf('r1').height, 20);
    expect(page.boxOf('r2').y - top, 65);
    expect(page.boxOf('r2').height, 20);
  });

  test('min-height and max-height rows read a row subgrid\'s items', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div id="k" style="display:grid;width:400px;min-height:200px;'
      'grid-template-columns:100px 100px;grid-template-rows:auto 1fr">'
      '<div style="grid-row:span 2;display:grid;grid-template-rows:subgrid">'
      '<div id="k1" style="height:80px"></div><div id="k2"></div></div>'
      '<div style="grid-row:span 2"></div></div>'
      '<div id="l" style="display:grid;width:400px;max-height:90px;'
      'grid-template-columns:100px 100px;grid-template-rows:1fr 1fr">'
      '<div style="grid-row:span 2;display:grid;grid-template-rows:subgrid">'
      '<div id="l1" style="height:80px"></div>'
      '<div id="l2" style="height:20px"></div></div>'
      '<div id="l3"></div></div>',
    );
    final k = page.boxOf('k').y;
    expect(page.boxOf('k2').y - k, 80);
    expect(page.boxOf('k2').height, 120);
    final l = page.boxOf('l').y;
    expect(page.boxOf('l2').y - l, 80);
    expect(page.boxOf('l3').height, 80);
  });
}
