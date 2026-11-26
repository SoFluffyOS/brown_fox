import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('accent-color is auto unless set, a colour, and inherited', () {
    final doc = StyledDocument(
      '<div id=d style="accent-color:#c00"><input id=c type=checkbox></div>'
      '<input id=a type=checkbox><div style="accent-color:red">'
      '<input id=s style="accent-color:auto"></div>',
    );
    expect(doc.styleOfId('a').keywordOf(Prop.accentColor), Kw.auto);
    final reset = doc.styleOfId('s');
    expect(reset.kindOf(Prop.accentColor), ValueKind.keyword);
    expect(reset.keywordOf(Prop.accentColor), Kw.auto);
    final inherited = doc.styleOfId('c');
    expect(inherited.kindOf(Prop.accentColor), ValueKind.color);
    expect(inherited.numberOf(Prop.accentColor).toInt(), 0xFFCC0000);
  });
}
