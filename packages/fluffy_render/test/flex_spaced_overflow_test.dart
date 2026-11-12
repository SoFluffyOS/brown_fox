import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Items overflowing a flex line under `justify-content: space-around` or
/// `space-evenly` start at the line's start, those values falling back to
/// a safe alignment, as Chrome lays them out (checked with
/// tool/geometry.sh, probe page t844).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const flex = 'display:flex;width:100px;margin-left:50px';
  const item = 'flex-shrink:0;height:20px';

  test('space-around and space-evenly overflow from the start', () {
    final page = layoutHtml(
      '<div style="$flex;justify-content:space-around">'
      '<div id="a" style="$item;width:160px"></div></div>'
      '<div style="$flex;justify-content:space-evenly">'
      '<div id="b" style="$item;width:80px"></div>'
      '<div id="c" style="$item;width:80px"></div></div>'
      '<div style="$flex;justify-content:center">'
      '<div id="d" style="$item;width:160px"></div></div>',
    );
    expect(page.boxOf('a').x, 50);
    expect(page.boxOf('b').x, 50);
    expect(page.boxOf('c').x, 130);
    expect(page.boxOf('d').x, 20);
  });

  test('reversed, right to left and down a column', () {
    final page = layoutHtml(
      '<div style="$flex;justify-content:space-around;'
      'flex-direction:row-reverse"><div id="a" style="$item;width:80px">'
      '</div><div id="b" style="$item;width:80px"></div></div>'
      '<div style="$flex;justify-content:space-around;direction:rtl">'
      '<div id="c" style="$item;width:160px"></div></div>'
      '<div id="g" style="$flex;justify-content:space-evenly;'
      'flex-direction:column;height:30px"><div id="d" style="flex-shrink:0;'
      'height:40px"></div><div style="$item"></div></div>',
    );
    expect(page.boxOf('a').x, 130);
    expect(page.boxOf('b').x, 50);
    expect(page.boxOf('c').x, -10);
    expect(page.boxOf('d').y, page.boxOf('g').y);
  });
}
