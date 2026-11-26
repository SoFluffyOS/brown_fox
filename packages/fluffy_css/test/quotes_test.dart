import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String generated(StyledDocument doc, String id, {required bool before}) =>
    doc.arena.textContent(doc.arena.pseudoOf(doc.byId(id), before: before));

void main() {
  test('open-quote and close-quote write the marks quotes names', () {
    final doc = StyledDocument(
      '<p id="a">x</p><p id="b" class="s">y</p><p id="c" class="n">z</p>'
      '<div class="s"><p id="d">w</p></div>',
      extraCss:
          r".s { quotes: '\2018' '\2019' } .n { quotes: none } "
          'p::before { content: open-quote } p::after { content: close-quote }',
    );
    String marks(String id) =>
        generated(doc, id, before: true) + generated(doc, id, before: false);
    expect(marks('a'), '“”');
    expect(marks('b'), '‘’');
    expect(marks('c'), '');
    expect(marks('d'), '‘’');
  });

  test('a quote mark escaped in its string, strings written together', () {
    // As Wikipedia's citation styles write them: `quotes:"\"""\"""'""'"`.
    final doc = StyledDocument(
      '<p id="a" class="t">x</p><p id="b" class="u">y</p>',
      extraCss:
          r'''.t { quotes: "\"""\"""'""'" } .u { quotes: "\"" "\"" } '''
          'p::before { content: open-quote } p::after { content: close-quote }',
    );
    String marks(String id) =>
        generated(doc, id, before: true) + generated(doc, id, before: false);
    expect(marks('a'), '""');
    expect(marks('b'), '""');
  });
}
