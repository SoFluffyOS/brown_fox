import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String generated(StyledDocument doc, String id, {required bool before}) =>
    doc.arena.textContent(doc.arena.pseudoOf(doc.byId(id), before: before));

String marks(StyledDocument doc, String id) =>
    generated(doc, id, before: true) + generated(doc, id, before: false);

// A quote inside another takes the pair of `quotes` for its depth, the
// last pair past them, as Chrome writes them; every quote took the first.
void main() {
  test('nested q elements take the pair of their depth', () {
    final doc = StyledDocument(
      '<p><q id="a">x<q id="b">y<q id="c">z</q></q></q>'
      '<q id="d">w</q></p>',
    );
    expect(marks(doc, 'a'), '“”');
    expect(marks(doc, 'b'), '‘’');
    expect(marks(doc, 'c'), '‘’');
    expect(marks(doc, 'd'), '“”');
  });

  test('pairs of quotes by depth, the last one past them', () {
    final doc = StyledDocument(
      '<p class="p"><q id="a">a<q id="b">b<q id="c">c<q id="d">d</q></q></q>'
      '</q></p>',
      extraCss: '.p { quotes: "A" "a" "B" "b" "C" "c" }',
    );
    expect(marks(doc, 'a'), 'Aa');
    expect(marks(doc, 'b'), 'Bb');
    expect(marks(doc, 'c'), 'Cc');
    expect(marks(doc, 'd'), 'Cc');
  });

  test('no-open-quote and two open quotes deepen what is inside', () {
    final doc = StyledDocument(
      '<p><span class="n"><q id="a">a</q></span>'
      '<span class="t" id="t">t<q id="b">u</q></span>'
      '<span class="c" id="c">z</span></p>',
      extraCss:
          '.n::before { content: no-open-quote } '
          '.n::after { content: no-close-quote } '
          '.t::before { content: open-quote open-quote } '
          '.t::after { content: close-quote close-quote } '
          '.c::after { content: close-quote }',
    );
    expect(marks(doc, 'a'), '‘’');
    expect(generated(doc, 't', before: true), '“‘');
    expect(generated(doc, 't', before: false), '’”');
    expect(marks(doc, 'b'), '‘’');
    // A close-quote with no quote open writes nothing.
    expect(generated(doc, 'c', before: false), '');
  });

  test('a quote inside one without marks still counts its depth', () {
    final doc = StyledDocument(
      '<p><q class="n" id="a">a<q class="m" id="b">b</q></q></p>',
      extraCss: '.n { quotes: none } .m { quotes: auto }',
    );
    expect(marks(doc, 'a'), '');
    expect(marks(doc, 'b'), '‘’');
  });
}
