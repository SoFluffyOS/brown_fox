import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A ::before or ::after that is a block splits the inline it belongs to,
// as a block element in it does, and its box is one of the inline's rects
// (gov.uk's copyright crest, a 112px block ::before of an inline link, was
// laid out in the line, the link 23px tall where Chrome has 136).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a block ::before splits its inline', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '#a::before { content: ""; display: block; padding-top: 112px }'
      '#b::after { content: ""; display: block; padding-top: 30px }'
      '</style><body style="margin:0;font:16px/16px Ahem">'
      '<div id="d"><a id="a">x</a></div><div id="e"><span id="b">y</span>'
      '</div></body>',
    );
    expect(doc.boxOf('d').height, 128);
    expect(doc.boxOf('e').height, 46);
    final rects = ClientRects(doc.layout);
    final link = rects.of(doc.byId('a'));
    // An empty piece where the inline starts, as Chrome lists it, then
    // the block and the line after it.
    expect(link.first.height, 0);
    expect(link[1].height, 112);
    expect(link.last.top, 112);
  });
}
