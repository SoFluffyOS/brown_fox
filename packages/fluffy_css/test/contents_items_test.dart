import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// The children of a display: contents element in a flex or grid container
// are its items, made blocks as its own children are (lego.com's logo link,
// in an <astro-island> that is contents, was an inline box in Chrome's
// flex header).
void main() {
  test('children of a contents box in a flex container are blocks', () {
    final doc = StyledDocument(
      '<div style="display:flex"><x-i style="display:contents">'
      '<x-j style="display:contents"><a id="a">x</a></x-j></x-i></div>'
      '<div><x-i style="display:contents"><a id="b">y</a></x-i></div>',
    );
    expect(doc.styleOfId('a').display, Kw.block);
    expect(doc.styleOfId('b').display, Kw.inline);
  });
}
