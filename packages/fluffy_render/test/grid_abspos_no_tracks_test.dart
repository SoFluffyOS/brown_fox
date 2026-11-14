import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The first line of a grid axis with no tracks stands at the content edge,
// so an out-of-flow item placed at line 1 starts there, as Chrome places it
// (probe page t1206 m).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('line 1 of an axis with no tracks is the content edge', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div id="g" style="display:grid;position:relative;width:300px;'
      'height:60px;grid-template-columns:100px 100px;'
      'border:5px solid;padding:7px">'
      '<div id="m" style="position:absolute;grid-column:auto/1;'
      'grid-row:1;inset:0"></div></div>',
    );
    final g = page.boxOf('g');
    expect(page.boxOf('m').x - g.x, 5);
    expect(page.boxOf('m').width, 7);
    expect(page.boxOf('m').y - g.y, 12);
    expect(page.boxOf('m').height, 67);
  });
}
