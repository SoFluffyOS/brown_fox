import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('scrollbar-gutter and scrollbar-width are read, both-edges in either '
      'order', () {
    final doc = StyledDocument(
      '<div id="a" style="scrollbar-gutter:stable"></div>'
      '<div id="b" style="scrollbar-gutter:both-edges stable"></div>'
      '<div id="c" style="scrollbar-gutter:both-edges"></div>'
      '<div id="d" style="scrollbar-width:thin"></div>',
    );
    expect(doc.styleOfId('a').keywordOf(Prop.scrollbarGutter), Kw.stable);
    expect(
      doc.styleOfId('b').keywordOf(Prop.scrollbarGutter),
      Kw.stableBothEdges,
    );
    expect(doc.styleOfId('c').keywordOf(Prop.scrollbarGutter), Kw.auto);
    expect(doc.styleOfId('d').keywordOf(Prop.scrollbarWidth), Kw.thin);
    expect(Kw.nameOf(Kw.stableBothEdges), 'stable both-edges');
  });
}
