import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// What follows the slash in `content` is the alternative text a screen
// reader speaks, which Chrome does not draw: MDN's external-link icons,
// `content: "\200b" / " (external)"`, drew " (external)" in a box an em
// wide, one letter a line, and the page grew 128px taller.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the alternative text of content is not drawn', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '#a::after { content: "x" / "alternative" }'
      '#b::after { content: "x" "y" / "alt" attr(title) }'
      '</style><body style="margin:0;font:10px/10px Ahem">'
      '<span id="a" style="display:inline-block"></span><br>'
      '<span id="b" style="display:inline-block" title="t"></span></body>',
    );
    expect(doc.boxOf('a').width, 10);
    expect(doc.boxOf('b').width, 20);
  });
}
