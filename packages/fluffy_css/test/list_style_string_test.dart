import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('list-style-type takes a string, kept quoted', () {
    final doc = StyledDocument(
      '<ul id="u"><li id="a">x</li></ul><ol><li id="b">y</li></ol>',
      extraCss:
          '#u { list-style-type: "→  " } ol { list-style: inside "\\2022" }',
    );
    final a = doc.styleOfId('a');
    expect(a.kindOf(Prop.listStyleType), ValueKind.atom);
    expect(doc.arena.atoms.resolve(a.rawAtom(Prop.listStyleType)), '"→  "');
    final b = doc.styleOfId('b');
    expect(doc.arena.atoms.resolve(b.rawAtom(Prop.listStyleType)), r'"\2022"');
    expect(b.keywordOf(Prop.listStylePosition), Kw.inside);
  });

  test('a keyword still parses as one', () {
    final doc = StyledDocument(
      '<ul><li id="a">x</li></ul>',
      extraCss: 'ul { list-style-type: square }',
    );
    expect(doc.styleOfId('a').keywordOf(Prop.listStyleType), Kw.square);
    expect(doc.styleOfId('a').kindOf(Prop.listStyleType), ValueKind.keyword);
  });
}
