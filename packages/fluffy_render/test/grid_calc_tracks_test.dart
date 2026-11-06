import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Track sizes written as `calc()` across lines, with a parenthesized
/// percentage, as the Guardian's carousels write them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a repeat of calc() tracks written over several lines', () {
    final page = layoutHtml(
      '<style>#g{display:grid;width:940px;column-gap:20px;'
      'grid-template-columns:repeat(\n\t\t\t\t2,calc(\n\t\t\t\t\t(50%) -'
      '\n\t\t\t\t\t\t10px\n\t\t\t\t)\n\t\t\t);}</style>'
      '<div id="g"><div id="a">a</div><div id="b">b</div></div>',
    );
    expect(page.boxOf('a').width, 460);
    expect(page.boxOf('b').x, 480);
  });
}
