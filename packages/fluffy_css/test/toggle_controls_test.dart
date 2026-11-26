import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// A checkbox or radio button the platform draws takes no padding and no
// border, as Blink's theme resets them (headless Chrome: a radio button
// with padding: 12px 20px is 13x13; troyhunt.com's subscribe form).
void main() {
  test('a drawn checkbox or radio button has no padding or border', () {
    final doc = StyledDocument(
      '<input id="r" type="radio"><input id="c" type="checkbox">'
      '<input id="n" type="radio" style="appearance:none">'
      '<input id="t" type="text">',
      extraCss: 'input { padding: 12px 20px; border: 3px solid }',
    );
    for (final id in ['r', 'c']) {
      final style = doc.styleOfId(id);
      expect(style.pxOf(Prop.paddingLeft), 0, reason: id);
      expect(style.pxOf(Prop.paddingTop), 0, reason: id);
      expect(style.pxOf(Prop.borderLeftWidth), 0, reason: id);
    }
    for (final id in ['n', 't']) {
      final style = doc.styleOfId(id);
      expect(style.pxOf(Prop.paddingLeft), 20, reason: id);
      expect(style.pxOf(Prop.borderLeftWidth), 3, reason: id);
    }
  });
}
