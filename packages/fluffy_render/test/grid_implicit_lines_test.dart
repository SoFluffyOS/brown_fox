import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lines that reach before the explicit grid add implicit tracks ahead of
/// it, and named lines count on into the implicit lines, as Chrome places
/// them (checked with tool/geometry.sh, probe pages t831 and t832).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String cell(String id, String place) =>
      '<div id="$id" style="$place;height:20px"></div>';

  test('a negative line before the explicit grid adds implicit tracks, '
      'sized from grid-auto-columns counted back', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:100px;'
      'grid-auto-columns:40px 60px">'
      '${cell('a', 'grid-column:-3')}${cell('b', 'grid-column:3')}'
      '${cell('c', '')}</div>',
    );
    expect(page.boxOf('a').x, 0);
    expect(page.boxOf('a').width, 60);
    // The explicit 100px track, then 40px, then b's 60px track.
    expect(page.boxOf('b').x, 200);
    expect(page.boxOf('b').width, 60);
    // The cursor stands past b, so c goes to the next row's first track.
    expect(page.boxOf('c').x, 0);
    expect(page.boxOf('c').y, 20);
  });

  test('named lines count from the end with a negative count and spans '
      'reach the nearest lines of their name', () {
    final page = layoutHtml(
      '<div style="display:grid;width:400px;grid-template-columns:[a] 50px '
      '[b a] 60px [a] 70px [b]">'
      '${cell('a2b2', 'grid-column:a 2 / b 2')}'
      '${cell('last', 'grid-column:a -1')}'
      '${cell('back', 'grid-column:span b / 4')}'
      '${cell('on', 'grid-column:1 / span a 2')}</div>',
    );
    expect(page.boxOf('a2b2').x, 50);
    expect(page.boxOf('a2b2').width, 130);
    expect(page.boxOf('last').x, 110);
    expect(page.boxOf('last').width, 70);
    expect(page.boxOf('back').x, 50);
    expect(page.boxOf('back').width, 130);
    expect(page.boxOf('on').x, 0);
    expect(page.boxOf('on').width, 110);
  });

  test('a name with too few lines runs on into the implicit lines', () {
    final page = layoutHtml(
      '<div style="display:grid;width:400px;grid-template-columns:[x] 50px '
      '[y] 50px [x] 50px;grid-auto-columns:30px">'
      '${cell('third', 'grid-column:x 3')}'
      '${cell('none', 'grid-column:nope;grid-row:2')}</div>',
    );
    // Lines 0 and 2 are called x; the third x is the first implicit line
    // after the explicit grid, one 30px track on.
    expect(page.boxOf('third').x, 180);
    expect(page.boxOf('third').width, 30);
    // A name no line has is the first implicit line after the grid too.
    expect(page.boxOf('none').x, 180);
    expect(page.boxOf('none').width, 30);
  });

  test('rows count named lines from the end and swap reversed lines', () {
    final page = layoutHtml(
      '<div style="display:grid;width:400px;grid-template-rows:[r] 30px [r] '
      '30px;grid-template-columns:1fr 1fr">'
      '<div id="last" style="grid-row:r -1;grid-column:2"></div>'
      '<div id="both" style="grid-row:-1 / -3"></div></div>',
    );
    expect(page.boxOf('last').y, 30);
    expect(page.boxOf('last').height, 30);
    expect(page.boxOf('both').y, 0);
    expect(page.boxOf('both').height, 60);
  });
}
