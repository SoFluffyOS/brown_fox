import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('font-optical-sizing is auto, none or inherited', () {
    final doc = StyledDocument(
      '<div id="a"><span id="b"></span></div><div id="c"></div>',
      extraCss:
          '#a { font-optical-sizing: none } #c { font-optical-sizing: x }',
    );
    expect(doc.styleOfId('a').keywordOf(Prop.fontOpticalSizing), Kw.none);
    expect(doc.styleOfId('b').keywordOf(Prop.fontOpticalSizing), Kw.none);
    expect(doc.styleOfId('c').keywordOf(Prop.fontOpticalSizing), Kw.auto);
  });
}
