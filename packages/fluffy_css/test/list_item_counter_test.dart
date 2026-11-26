import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String before(StyledDocument doc, String id) =>
    doc.arena.textContent(doc.arena.pseudoOf(doc.byId(id), before: true));

String? marker(StyledDocument doc, String id) =>
    doc.engine.markerOf(doc.byId(id))?.content;

// `list-item` is a counter every list item steps on by one and every list
// resets, as Chrome counts it for `counter()` in `content`.
void main() {
  test('::marker content shows counter(list-item)', () {
    final doc = StyledDocument(
      '<ol><li id="a">x</li><li id="b">y</li>'
      '<li id="c" class="r">z</li></ol>'
      '<ol start="7"><li id="d">x</li><li id="e">y</li></ol>'
      '<ul><li id="f">x</li></ul>',
      extraCss:
          'li::marker { content: counter(list-item) ") " } '
          'li.r::marker { content: counter(list-item, upper-roman) ". " }',
    );
    expect(marker(doc, 'a'), '1) ');
    expect(marker(doc, 'b'), '2) ');
    expect(marker(doc, 'c'), 'III. ');
    expect(marker(doc, 'd'), '7) ');
    expect(marker(doc, 'e'), '8) ');
    expect(marker(doc, 'f'), '1) ');
  });

  test('::before content shows counter(list-item), value unseen', () {
    final doc = StyledDocument(
      '<ol><li id="a">x</li><li id="b">y</li><li id="c" value="5">z</li>'
      '<li id="d">w</li></ol>',
      extraCss: 'li::before { content: counter(list-item) ". " }',
    );
    expect(before(doc, 'a'), '1. ');
    expect(before(doc, 'b'), '2. ');
    expect(before(doc, 'c'), '3. ');
    expect(before(doc, 'd'), '4. ');
  });

  test('nested lists start their own list-item; reversed counts down', () {
    final doc = StyledDocument(
      '<ol><li id="a">x<ol><li id="b">y</li><li id="c">z</li></ol></li>'
      '<li id="d">w</li></ol>'
      '<ol reversed><li id="e">x</li><li id="f">y</li></ol>',
      extraCss:
          'li::marker { content: counters(list-item, ".") " " } '
          'ol[reversed] > li::marker { content: counter(list-item) ") " }',
    );
    expect(marker(doc, 'a'), '1 ');
    expect(marker(doc, 'b'), '1.1 ');
    expect(marker(doc, 'c'), '1.2 ');
    expect(marker(doc, 'd'), '2 ');
    expect(marker(doc, 'e'), '0) ');
    expect(marker(doc, 'f'), '-1) ');
  });

  test('counter-increment naming list-item replaces the step of one', () {
    final doc = StyledDocument(
      '<ol><li id="a">x</li><li id="b" class="i">y</li><li id="c">z</li>'
      '</ol>',
      extraCss:
          'li::before { content: counter(list-item) } '
          '.i { counter-increment: list-item 5 }',
    );
    expect(before(doc, 'a'), '1');
    expect(before(doc, 'b'), '6');
    expect(before(doc, 'c'), '7');
  });

  test('counter-set applies after counter-increment', () {
    final doc = StyledDocument(
      '<div class="z"><p id="a">x</p><p id="b" class="s">y</p></div>',
      extraCss:
          '.z { counter-reset: n } p { counter-increment: n 5 } '
          '.s { counter-set: n 2 } p::before { content: counter(n) }',
    );
    expect(before(doc, 'a'), '5');
    expect(before(doc, 'b'), '2');
  });
}
