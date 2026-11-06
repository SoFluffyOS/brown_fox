import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `contain: size` sizes a box as if it held nothing: its content gives it
/// no height and no intrinsic width, and what it holds overflows it
/// (basecamp's stacked project views, sized by the grid cell around them).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a size-contained block is as tall as if it were empty', () {
    final page = layoutHtml(
      '<div id="a" style="contain:size;padding:5px">'
      '<div style="height:100px"></div></div>'
      '<div id="b" style="contain:strict"><div style="height:100px"></div>'
      '</div>',
    );
    expect(page.boxOf('a').height, 10);
    expect(page.boxOf('b').height, 0);
  });

  test('a size-contained grid item takes the row the others size', () {
    final page = layoutHtml(
      '<div style="display:grid">'
      '<div style="grid-area:1/1;height:50px"></div>'
      '<div id="c" style="grid-area:1/1;contain:size;display:grid;'
      'grid-template-rows:minmax(0,1fr)"><div id="d" style="overflow:clip">'
      '<div style="height:200px"></div></div></div></div>',
    );
    expect(page.boxOf('c').height, 50);
    expect(page.boxOf('d').height, 50);
  });

  test('a size-contained float shrinks to nothing', () {
    final page = layoutHtml(
      '<div id="e" style="float:left;contain:size">wide words here</div>',
    );
    expect(page.boxOf('e').width, 0);
  });
}
