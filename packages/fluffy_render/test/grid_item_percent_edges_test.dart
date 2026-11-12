import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A grid item's percentage margins and padding are of its grid area's
/// width, not the container's, as Chrome resolves them (checked with
/// tool/geometry.sh, probe page t836).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a stretched item takes its percentage margins of its area', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:1fr 1fr">'
      '<div style="height:20px"></div>'
      '<div id="left" style="height:20px;margin-left:10%"></div></div>'
      '<div style="display:grid;width:300px;grid-template-columns:100px '
      '200px"><div style="height:20px"></div>'
      '<div id="right" style="height:20px;margin-right:10%"></div></div>',
    );
    expect(page.boxOf('left').x, 165);
    expect(page.boxOf('left').width, 135);
    expect(page.boxOf('right').x, 100);
    expect(page.boxOf('right').width, 180);
  });

  test('rows hold percentage padding and margins of the area', () {
    final page = layoutHtml(
      '<div id="g" style="display:grid;width:300px;grid-template-columns:'
      '150px 150px;align-items:start">'
      '<div id="pad" style="height:0;padding:10%"></div>'
      '<div id="margin" style="height:20px;margin-bottom:20%"></div></div>',
    );
    expect(page.boxOf('pad').width, 150);
    expect(page.boxOf('pad').height, 30);
    expect(page.boxOf('g').height, 50);
  });
}
