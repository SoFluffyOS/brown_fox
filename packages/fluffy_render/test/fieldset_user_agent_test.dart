import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fieldset has Chrome's 2px border and is never narrower than its
/// content at its narrowest (`min-inline-size: min-content`), as Chrome
/// lays it out (checked with tool/geometry.sh, probe pages t853, t855 and
/// t858).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a fieldset has a 2px border', () {
    final page = layoutHtml(
      '<fieldset id="a" style="width:100px;padding:0"></fieldset>',
    );
    expect(page.boxOf('a').width, 104);
    expect(page.boxOf('a').height, 4);
  });

  test('a fieldset is as wide as its content at its narrowest', () {
    final page = layoutHtml(
      '<div style="width:100px"><fieldset id="a">'
      '<div style="width:200px;height:10px"></div></fieldset></div>'
      '<div style="width:100px"><fieldset id="b" style="min-width:0">'
      '<div style="width:200px;height:10px"></div></fieldset></div>',
    );
    // 200 + 0.75em padding (7.5px) on each side + 2px borders.
    expect(page.boxOf('a').width, 219);
    expect(page.boxOf('b').width, 96);
  });
}
