import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text that does not wrap is measured as it is shaped, whatever
/// `word-break: break-word` or `overflow-wrap: anywhere` allow: the breaks
/// min-content adds between its letters cut Arabic letters from the ones
/// they join (arwiki's edit links; checked with tool/line_probe.sh, page
/// arabic, cases a12 to a14).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double widthOf(String wrap) => layoutHtml(
    '<div style="$wrap;font:10px/10px Ahem"><span id="b" '
    'style="display:inline-block;white-space:pre">ab cd</span></div>',
  ).boxOf('b').width;

  test('an inline block of pre text is as wide as its text', () {
    expect(widthOf('word-break:normal'), 50);
    expect(widthOf('word-break:break-word'), 50);
    expect(widthOf('overflow-wrap:anywhere'), 50);
  });

  test('its text keeps no break the measure added', () {
    final page = layoutHtml(
      '<div style="word-break:break-word;font:10px/10px Ahem;width:20px">'
      '<span id="b" style="display:inline-block;white-space:nowrap">'
      'abcd</span></div>',
    );
    expect(page.boxOf('b').width, 40);
    expect(page.boxOf('b').height, 10);
  });
}
