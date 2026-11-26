import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('resize is none unless set, auto on a text area', () {
    final doc = StyledDocument(
      '<div id=d></div><textarea id=t></textarea>'
      '<textarea id=n style="resize:none"></textarea>'
      '<div id=v style="resize:vertical;overflow:auto"></div><div id=a style="resize:auto"></div>',
    );
    expect(doc.styleOfId('d').keywordOf(Prop.resize), Kw.none);
    expect(doc.styleOfId('a').keywordOf(Prop.resize), Kw.auto);
    expect(doc.styleOfId('t').keywordOf(Prop.resize), Kw.auto);
    expect(doc.styleOfId('n').keywordOf(Prop.resize), Kw.none);
    expect(doc.styleOfId('v').keywordOf(Prop.resize), Kw.vertical);
  });
}
