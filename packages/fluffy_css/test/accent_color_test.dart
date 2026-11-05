import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  test('accent-color is auto unless set, a colour, and inherited', () {
    final doc = StyledDocument(
      '<div id=d style="accent-color:#c00"><input id=c type=checkbox></div>'
      '<input id=a type=checkbox><input id=s style="accent-color:auto">',
    );
    expect(doc.styleOfId('a').keywordOf(Prop.accentColor), Kw.auto);
    expect(doc.styleOfId('s').keywordOf(Prop.accentColor), Kw.auto);
    final inherited = doc.styleOfId('c');
    expect(inherited.kindOf(Prop.accentColor), ValueKind.color);
    expect(inherited.numberOf(Prop.accentColor).toInt(), 0xFFCC0000);
  });
}
