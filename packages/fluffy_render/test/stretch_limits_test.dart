import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A grid item stretched across its area and a flex item stretched across
/// a column are kept within their min-width and max-width, as Chrome keeps
/// them (checked with tool/line_probe.sh, page stretchlimits).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a stretched grid item is no wider than its max-width', () {
    final page = layoutHtml(
      '<div style="display:grid;width:400px">'
      '<div id="a" style="max-width:100px;height:10px"></div>'
      '<div id="b" style="max-width:50%;padding:0 5px;height:10px"></div>'
      '</div>',
    );
    expect(page.boxOf('a').width, 100);
    expect(page.boxOf('b').width, 210);
  });

  test('a flex item stretched across a column is no wider than its '
      'max-width', () {
    final page = layoutHtml(
      '<div style="display:flex;flex-direction:column;width:400px">'
      '<div id="a" style="max-width:100px;height:10px"></div>'
      '<div id="b" style="max-width:50%;height:10px"></div></div>',
    );
    expect(page.boxOf('a').width, 100);
    expect(page.boxOf('b').width, 200);
  });
}
