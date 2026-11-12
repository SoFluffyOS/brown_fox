import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Grid items aligned by `baseline` or `last baseline` share the baseline
/// of the other items so aligned in their row, an item with none standing
/// on its bottom edge, and the row grows to hold them, as Chrome lays them
/// out (checked with tool/geometry.sh, probe page t843).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const grid = 'display:grid;width:300px;grid-template-columns:repeat(3,60px)';

  test('first baselines line up and the row grows', () {
    final page = layoutHtml(
      '<div id="g" style="$grid;align-items:baseline">'
      '<div id="a" style="height:40px"></div>'
      '<div id="b" style="height:10px;margin-top:5px"></div>'
      '<div id="c" style="padding-top:15px">x</div></div>'
      '<div style="$grid;align-items:baseline">'
      '<div id="d" style="padding-top:15px">x</div><div id="e">x</div>'
      '</div>',
    );
    final top = page.boxOf('g').y;
    expect(page.boxOf('a').y, top);
    expect(page.boxOf('b').y - top, 30);
    expect(page.boxOf('e').y - page.boxOf('d').y, 15);
    final c = page.boxOf('c');
    expect(page.boxOf('g').height, c.y - top + c.height);
  });

  test('last baselines line up at the end of the row', () {
    final page = layoutHtml(
      '<div id="g" style="$grid;align-items:last baseline">'
      '<div id="a" style="height:40px"></div>'
      '<div id="b" style="height:10px;margin-bottom:5px"></div></div>'
      '<div id="h" style="$grid;grid-template-rows:50px;'
      'align-items:last baseline"><div id="c" style="height:20px"></div>'
      '<div id="d" style="height:10px;margin-bottom:6px"></div></div>',
    );
    final top = page.boxOf('g').y;
    expect(page.boxOf('g').height, 45);
    expect(page.boxOf('a').y, top);
    expect(page.boxOf('b').y - top, 30);
    final row = page.boxOf('h').y;
    expect(page.boxOf('c').y - row, 24);
    expect(page.boxOf('d').y - row, 34);
  });

  test('align-self in a fixed row, spanning items and auto margins', () {
    final page = layoutHtml(
      '<div id="g" style="$grid;grid-template-rows:60px">'
      '<div id="a" style="align-self:baseline;height:30px"></div>'
      '<div id="b" style="align-self:baseline;height:20px;margin-top:7px">'
      '</div><div id="c" style="align-self:end;height:10px"></div></div>'
      '<div id="h" style="$grid;align-items:baseline">'
      '<div style="height:30px"></div>'
      '<div id="d" style="grid-row:span 2;height:10px"></div>'
      '<div id="e" style="margin-top:auto;height:10px"></div>'
      '<div id="f" style="height:5px"></div></div>',
    );
    final top = page.boxOf('g').y;
    expect(page.boxOf('a').y, top);
    expect(page.boxOf('b').y - top, 10);
    expect(page.boxOf('c').y - top, 50);
    final row = page.boxOf('h').y;
    expect(page.boxOf('d').y - row, 20);
    expect(page.boxOf('e').y - row, 20);
    expect(page.boxOf('f').y - row, 30);
    expect(page.boxOf('h').height, 35);
  });
}
