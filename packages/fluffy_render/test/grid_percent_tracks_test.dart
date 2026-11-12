import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Percentage tracks of an axis with no definite size are sized as auto,
/// then taken of the size that gives the grid, as Chrome lays them out
/// (checked with tool/geometry.sh, probe page t837).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a shrink-to-fit grid of percentage columns is as wide as its '
      'items', () {
    final page = layoutHtml(
      '<div id="float" style="float:left"><div style="display:grid;'
      'grid-template-columns:50% 50%"><div style="width:40px;height:10px">'
      '</div><div id="second" style="width:60px;height:10px"></div></div>'
      '</div>',
    );
    expect(page.boxOf('float').width, 100);
    expect(page.boxOf('second').x, 50);
  });

  test('percentage rows of an auto-height grid are taken of the height '
      'their content gives', () {
    final page = layoutHtml(
      '<div id="g" style="display:grid;width:300px;grid-template-rows:25% '
      '100px"><div style="height:20px"></div><div id="second"></div></div>',
    );
    expect(page.boxOf('g').height, 120);
    expect(page.boxOf('second').y, 30);
    expect(page.boxOf('second').height, 100);
  });

  test('a percentage row gap of an auto-height grid is taken of the '
      'height its rows give', () {
    final page = layoutHtml(
      '<div id="g" style="display:grid;width:300px;row-gap:10%">'
      '<div style="height:20px"></div><div id="second" style="height:30px">'
      '</div></div>',
    );
    expect(page.boxOf('g').height, 50);
    expect(page.boxOf('second').y, 25);
  });
}
