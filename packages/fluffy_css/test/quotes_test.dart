import 'package:fluffy_css/testing/testing.dart';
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
}
