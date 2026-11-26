import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('scroll-behavior is auto unless set and is not inherited', () {
    final doc = StyledDocument(
      '<div id="d"><p id="p">x</p></div><div id="e"></div>',
      extraCss: '#d { scroll-behavior: smooth } #e { scroll-behavior: bogus }',
    );
    expect(doc.styleOfId('d').keywordOf(Prop.scrollBehavior), Kw.smooth);
    expect(doc.styleOfId('p').keywordOf(Prop.scrollBehavior), Kw.auto);
    expect(doc.styleOfId('e').keywordOf(Prop.scrollBehavior), Kw.auto);
  });
}
