import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The area of an item spanning several tracks takes in the space
/// `justify-content` and `align-content` distribute between them, as
/// Chrome lays it out (checked with tool/geometry.sh, probe page t840).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('space-between widens the area of a spanning item', () {
    final page = layoutHtml(
      '<div style="display:grid;width:400px;grid-template-columns:'
      'repeat(3,60px);justify-content:space-between">'
      '<div id="a" style="grid-column:1/3;height:10px"></div>'
      '<div id="b" style="grid-column:2/4;height:10px"></div>'
      '<div id="c" style="grid-column:1/4;height:10px;width:20px;'
      'justify-self:center"></div></div>',
    );
    expect(page.boxOf('a').x, 0);
    expect(page.boxOf('a').width, closeTo(230, 0.01));
    expect(page.boxOf('b').x, closeTo(170, 0.01));
    expect(page.boxOf('b').width, closeTo(230, 0.01));
    expect(page.boxOf('c').x, closeTo(190, 0.01));
  });

  test('space-around with a gap, and space-evenly right to left', () {
    final page = layoutHtml(
      '<div style="display:grid;width:400px;grid-template-columns:'
      'repeat(3,60px);justify-content:space-around;column-gap:10px">'
      '<div id="a" style="grid-column:1/3;height:10px"></div>'
      '<div id="b" style="grid-column:2/4;height:10px;width:10px;'
      'justify-self:end"></div></div>'
      '<div style="display:grid;width:400px;grid-template-columns:'
      'repeat(3,60px);justify-content:space-evenly;direction:rtl">'
      '<div id="c" style="grid-column:1/3;height:10px"></div>'
      '<div id="d" style="grid-column:3;height:10px"></div></div>',
    );
    expect(page.boxOf('a').x, closeTo(33.33, 0.01));
    expect(page.boxOf('a').width, closeTo(196.67, 0.01));
    expect(page.boxOf('b').x, closeTo(356.67, 0.01));
    expect(page.boxOf('c').x, closeTo(170, 0.01));
    expect(page.boxOf('c').width, closeTo(175, 0.01));
    expect(page.boxOf('d').x, closeTo(55, 0.01));
  });

  test('align-content space-between makes a spanning item taller', () {
    final page = layoutHtml(
      '<div style="display:grid;width:200px;height:200px;'
      'grid-template-rows:30px 30px 30px;align-content:space-between">'
      '<div id="a" style="grid-row:1/3"></div>'
      '<div id="b" style="grid-row:2/4;height:20px;align-self:end"></div>'
      '</div>',
    );
    expect(page.boxOf('a').height, closeTo(115, 0.01));
    expect(page.boxOf('b').y, closeTo(180, 0.01));
  });
}
