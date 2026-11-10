import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `ex` is the x-height of the element's own font, as Chrome reads it from
// the font, not a fixed share of the font size: Ahem's x-height is 0.8em,
// so 10ex of 10px Ahem is 80px where a fixed 0.528em made it 52.8px
// (openprops' range tracks, `.5ex` of system-ui: Chrome 4.28px, engine
// 4.22). A font size in ex is measured in the parent's font.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ex is the x-height of the element\'s font', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="width:10ex;height:1px"></div>'
      '<div id="b" style="width:5ex;height:1px;font-size:20px"></div>'
      '<div id="c" style="font-size:2ex;width:10em;height:1px"></div>',
    );
    expect(doc.boxOf('a').width, 80);
    expect(doc.boxOf('b').width, 80);
    expect(doc.boxOf('c').width, 160);
  });
}
