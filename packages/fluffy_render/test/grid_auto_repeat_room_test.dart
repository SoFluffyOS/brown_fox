import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// repeat(auto-fill) counts its repetitions from a max size where the grid
// has no size of its own, the most that fit, or else from a min size, the
// fewest that fill it; the line names inside it repeat with its tracks.
// Numbers from Chrome (probe page t1200).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('columns of a shrink-to-fit grid from max-width and min-width', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="float:left"><div id="g" style="display:grid;'
      'min-width:350px;grid-template-columns:'
      'repeat(auto-fill,minmax(100px,1fr));gap:10px">'
      '<div style="height:10px"></div><div style="height:10px"></div>'
      '<div style="height:10px"></div><div id="a4" style="height:10px">'
      '</div></div></div>'
      '<div style="float:left;clear:left"><div id="h" style="display:grid;'
      'max-width:250px;grid-template-columns:'
      'repeat(auto-fill,minmax(60px,1fr));gap:10px">'
      '<div style="height:10px"></div><div style="height:10px"></div>'
      '<div id="b3" style="height:10px"></div>'
      '<div id="b4" style="height:10px"></div></div></div>',
    );
    // Four columns are the fewest that fill 350.
    expect(page.boxOf('g').width, 430);
    expect(page.boxOf('a4').x, 330);
    expect(page.boxOf('a4').y, page.boxOf('g').y);
    // Three are the most that fit 250.
    expect(page.boxOf('h').width, 200);
    expect(page.boxOf('b3').x, 140);
    expect(page.boxOf('b4').x, 0);
  });

  test('rows of a grid with no height from max-height and min-height', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div id="m" style="display:grid;width:300px;max-height:100px;'
      'grid-template-rows:repeat(auto-fill,30px);grid-auto-flow:column">'
      '<div></div><div></div><div id="m3"></div><div id="m4"></div></div>'
      '<div id="n" style="display:grid;width:300px;min-height:70px;'
      'grid-template-rows:repeat(auto-fill,30px);grid-auto-flow:column">'
      '<div></div><div></div><div id="n3"></div><div id="n4"></div></div>',
    );
    expect(page.boxOf('m').height, 90);
    expect(page.boxOf('m3').y, page.boxOf('m').y + 60);
    expect(page.boxOf('m4').x, 150);
    expect(page.boxOf('m4').y, page.boxOf('m').y);
    expect(page.boxOf('n').height, 90);
    expect(page.boxOf('n3').y, page.boxOf('n').y + 60);
    expect(page.boxOf('n4').x, 150);
  });

  test('line names inside an auto repeat', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:repeat(auto-fill,[x] 60px [y]);gap:10px">'
      '<div id="a" style="grid-column:x 3 / y 4;height:10px"></div></div>',
    );
    expect(page.boxOf('a').x, 140);
    expect(page.boxOf('a').width, 130);
  });
}
