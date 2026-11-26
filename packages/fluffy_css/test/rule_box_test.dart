import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('a rule has a 1px gray inset border all round, as in Chrome, so it '
      'stands 2px tall', () {
    final doc = StyledDocument('<hr id="h">');
    final style = doc.styleOfId('h');
    for (final side in [
      Prop.borderTopWidth,
      Prop.borderRightWidth,
      Prop.borderBottomWidth,
      Prop.borderLeftWidth,
    ]) {
      expect(style.pxOf(side), 1, reason: '$side');
    }
    expect(style.keywordOf(Prop.borderTopStyle), Kw.inset);
    expect(style.keywordOf(Prop.borderBottomStyle), Kw.inset);
    expect(style.color, 0xFF808080);
    expect(style.isAuto(Prop.marginLeft), isTrue);
    expect(style.lengthOf(Prop.marginTop, 0), 8);
  });
}
