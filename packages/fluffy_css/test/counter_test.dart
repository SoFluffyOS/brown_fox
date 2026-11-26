import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String before(StyledDocument doc, String id) =>
    doc.arena.textContent(doc.arena.pseudoOf(doc.byId(id), before: true));

void main() {
  test('counter() numbers the elements that increment it', () {
    final doc = StyledDocument(
      '<div><p id="a">x</p><p id="b">y</p><p id="c">z</p></div>',
      extraCss:
          'div { counter-reset: n } p { counter-increment: n } '
          'p::before { content: counter(n) ". " }',
    );
    expect(
      [before(doc, 'a'), before(doc, 'b'), before(doc, 'c')],
      [
        '1. ',
        '2. ',
        '3. ',
      ],
    );
  });

  test('a reset on a nested element starts a counter of its own', () {
    final doc = StyledDocument(
      '<ol><li id="a">a<ol><li id="b">b</li><li id="c">c</li></ol></li>'
      '<li id="d">d</li></ol>',
      extraCss:
          'ol { counter-reset: item } li { counter-increment: item } '
          'li::before { content: counters(item, ".") }',
    );
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd']) before(doc, id),
      ],
      [
        '1',
        '1.1',
        '1.2',
        '2',
      ],
    );
  });

  test('increments take their amount, and set and styles are honoured', () {
    final doc = StyledDocument(
      '<p id="a">x</p><p id="b">y</p><p id="c">z</p>',
      extraCss:
          'body { counter-reset: n 4 } #a { counter-increment: n 2 } '
          '#b { counter-set: n 9 } #c { counter-increment: n } '
          'p::before { content: counter(n, upper-roman) "/" '
          'counter(n, lower-alpha) "/" counter(n, decimal-leading-zero) }',
    );
    expect(before(doc, 'a'), 'VI/f/06');
    expect(before(doc, 'b'), 'IX/i/09');
    expect(before(doc, 'c'), 'X/j/10');
  });

  test('a counter first used without a reset starts at zero', () {
    final doc = StyledDocument(
      '<p id="a">x</p><p id="b">y</p>',
      extraCss: 'p { counter-increment: k } p::before { content: counter(k) }',
    );
    expect([before(doc, 'a'), before(doc, 'b')], ['1', '2']);
  });

  test('elements that are not displayed leave the counters alone', () {
    final doc = StyledDocument(
      '<div style="display:none"><p id="hidden">x</p></div><p id="a">y</p>',
      extraCss:
          'body { counter-reset: n } p { counter-increment: n } '
          'p::before { content: counter(n) }',
    );
    expect(before(doc, 'a'), '1');
  });

  test('the numbers follow a change to the document', () {
    final doc = StyledDocument(
      '<p id="a">x</p><p id="b">y</p><p id="c">z</p>',
      extraCss:
          'body { counter-reset: n } p { counter-increment: n } '
          'p::before { content: counter(n) }',
    );
    expect([before(doc, 'a'), before(doc, 'c')], ['1', '3']);
    doc.arena.setAttribute(doc.byId('b'), Atoms.style, 'display:none');
    doc.engine.resolveAll();
    expect(before(doc, 'c'), '2');
  });
}
