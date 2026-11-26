import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// The `type` attribute of a list or list item gives its list-style-type as
// Chrome maps it: `1`, `a`, `A`, `i` and `I`, told apart by case, on an
// `<ol>` or `<li>`, and `disc`, `circle` and `square` on a `<ul>` or `<li>`;
// a rule of the page wins over it. `decimal-leading-zero`, `lower-latin`,
// `upper-latin` and `lower-greek` are styles of their own; they were taken
// for unknown ones and drawn as decimal, and the attribute was ignored.
void main() {
  int typeOf(StyledDocument doc, String id) =>
      doc.styleOfId(id).keywordOf(Prop.listStyleType);

  test('an ol and an li take their numbering from type', () {
    final doc = StyledDocument(
      '<ol id="a" type="a"><li id="b">x</li><li id="c" type="I">x</li>'
      '<li id="d" type="i">x</li></ol><ol id="e" type="A"></ol>'
      '<ol id="f" type="1" style="list-style-type:lower-roman"></ol>'
      '<ol id="g" type="square"></ol>',
    );
    expect(typeOf(doc, 'a'), Kw.lowerAlpha);
    expect(typeOf(doc, 'b'), Kw.lowerAlpha);
    expect(typeOf(doc, 'c'), Kw.upperRoman);
    expect(typeOf(doc, 'd'), Kw.lowerRoman);
    expect(typeOf(doc, 'e'), Kw.upperAlpha);
    expect(typeOf(doc, 'f'), Kw.lowerRoman);
    expect(typeOf(doc, 'g'), Kw.decimal);
  });

  test('a ul and an li take their shape from type', () {
    final doc = StyledDocument(
      '<ul id="a" type="square"><li id="b">x</li><li id="c" type="Circle">'
      'x</li></ul><ul id="d" type="a"></ul>',
    );
    expect(typeOf(doc, 'a'), Kw.square);
    expect(typeOf(doc, 'b'), Kw.square);
    expect(typeOf(doc, 'c'), Kw.circle);
    expect(typeOf(doc, 'd'), Kw.disc);
  });

  test('the newer counter styles are styles of their own', () {
    final doc = StyledDocument(
      '<ol id="a" style="list-style-type:decimal-leading-zero"></ol>'
      '<ol id="b" style="list-style-type:lower-latin"></ol>'
      '<ol id="c" style="list-style-type:upper-latin"></ol>'
      '<ol id="d" style="list-style:lower-greek inside"></ol>',
    );
    expect(typeOf(doc, 'a'), Kw.decimalLeadingZero);
    expect(typeOf(doc, 'b'), Kw.lowerLatin);
    expect(typeOf(doc, 'c'), Kw.upperLatin);
    expect(typeOf(doc, 'd'), Kw.lowerGreek);
  });

  test('counters write them as Chrome does', () {
    expect(formatCounter(2, 'decimal-leading-zero'), '02');
    expect(formatCounter(-2, 'decimal-leading-zero'), '-2');
    expect(formatCounter(-12, 'decimal-leading-zero'), '-12');
    expect(formatCounter(2, 'lower-greek'), 'β');
    expect(formatCounter(25, 'lower-greek'), 'αα');
    expect(formatCounter(0, 'lower-greek'), '0');
  });
}
