import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A replaced box of auto width keeps its ratio within its min-height and
/// max-height, as Chrome sizes it (CSS 2.1 section 10.4; checked with
/// tool/line_probe.sh, page replacedratio).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const svg =
      '<svg id="s" width="32" height="32" viewBox="0 0 18 32" '
      'style="width:auto;max-height:20px;overflow:visible;STYLE"></svg>';

  test('a 32 by 32 svg with max-height 20px is 20 wide', () {
    final page = layoutHtml(
      '<div>${svg.replaceFirst('STYLE', 'display:block')}</div>',
    );
    final box = page.boxOf('s');
    expect((box.width, box.height), (20, 20));
  });

  test('min-height widens it the same way', () {
    final page = layoutHtml(
      '<div><svg id="s" width="32" height="32" style="width:auto;'
      'min-height:40px;display:block"></svg></div>',
    );
    final box = page.boxOf('s');
    expect((box.width, box.height), (40, 40));
  });

  test('in a flex row it is as wide as the height it stands at gives', () {
    final page = layoutHtml(
      '<div style="display:flex;align-items:center;height:36px">'
      '${svg.replaceFirst('STYLE', '')}</div>',
    );
    final box = page.boxOf('s');
    expect((box.width, box.height), (20, 20));
  });
}
