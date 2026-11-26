import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// column-rule and its longhands, as Chrome computes them: the shorthand
// sets each part it leaves out to its initial value, and the width is
// snapped as a border's is, though not zeroed for a rule of no style.
void main() {
  test('the shorthand sets width, style and color in any order', () {
    final doc = StyledDocument(
      '<div id=a style="column-rule: red 4px dashed"></div>'
      '<div id=b style="column-rule: solid"></div>'
      '<div id=c style="-webkit-column-rule: 2px double blue"></div>'
      '<div id=d></div>',
    );
    final a = doc.styleOfId('a');
    expect(a.pxOf(Prop.columnRuleWidth), 4);
    expect(a.keywordOf(Prop.columnRuleStyle), Kw.dashed);
    expect(a.numberOf(Prop.columnRuleColor).toInt(), 0xFFFF0000);
    final b = doc.styleOfId('b');
    expect(b.pxOf(Prop.columnRuleWidth), 3);
    expect(b.keywordOf(Prop.columnRuleStyle), Kw.solid);
    expect(b.kindOf(Prop.columnRuleColor), ValueKind.currentColor);
    final c = doc.styleOfId('c');
    expect(c.keywordOf(Prop.columnRuleStyle), Kw.doubleLine);
    expect(c.numberOf(Prop.columnRuleColor).toInt(), 0xFF0000FF);
    final d = doc.styleOfId('d');
    expect(d.keywordOf(Prop.columnRuleStyle), Kw.none);
    expect(d.pxOf(Prop.columnRuleWidth), 3);
  });

  test('the width is snapped as a border width', () {
    final doc = StyledDocument(
      '<div id=a style="column-rule: 2.5px solid"></div>'
      '<div id=b style="column-rule: 0.5px dotted"></div>'
      '<div id=c style="column-rule-width: thin"></div>',
    );
    expect(doc.styleOfId('a').pxOf(Prop.columnRuleWidth), 2);
    expect(doc.styleOfId('b').pxOf(Prop.columnRuleWidth), 1);
    expect(doc.styleOfId('c').pxOf(Prop.columnRuleWidth), 1);
  });
}
