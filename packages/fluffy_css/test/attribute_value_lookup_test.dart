import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// Rules testing an attribute's value with `=` are answered by looking the
// element's value up once, the others one by one; both must keep answering
// as the matcher does, `i` rules in any case and none past the value named.
void main() {
  test('= rules hold for exactly the value they name', () {
    final doc = StyledDocument(
      '<input id="a" type="date"><input id="b" type="Date">'
      '<input id="c" type="RADIO"><input id="d" type="datetime">'
      '<input id="e" type="time"><input id="f">'
      '<p id="g" title="t1">x</p><p id="h" title="t12">y</p>',
      extraCss:
          'input[type="date"] { color: rgb(255, 0, 0) } '
          'input[type="radio" i] { color: rgb(0, 0, 255) } '
          'input[type="time"][type="time"] { color: rgb(0, 128, 0) } '
          'input[type^="date"] { width: 7px } '
          '[title="t1"] { color: rgb(0, 128, 0) } '
          '[title|="t1"] { width: 9px }',
    );
    int color(String id) => doc.styleOfId(id).color;
    expect(color('a'), 0xFFFF0000);
    expect(color('b'), 0xFF000000);
    expect(color('c'), 0xFF0000FF);
    expect(color('d'), 0xFF000000);
    expect(color('e'), 0xFF008000);
    expect(color('f'), 0xFF000000);
    expect(color('g'), 0xFF008000);
    expect(color('h'), 0xFF000000);
    for (final id in ['a', 'd']) {
      expect(doc.styleOfId(id).pxOf(Prop.width), 7, reason: id);
    }
    expect(doc.styleOfId('b').pxOf(Prop.width), isNot(7));
    expect(doc.styleOfId('g').pxOf(Prop.width), 9);
    expect(doc.styleOfId('h').pxOf(Prop.width), isNot(9));
  });

  test(
    'two elements answering alike share their answers, the next does not',
    () {
      final doc = StyledDocument(
        '<ul><li><input id="a" type="checkbox"></li>'
        '<li><input id="b" type="checkbox"></li>'
        '<li><input id="c" type="radio"></li></ul>',
        extraCss:
            'li input[type="checkbox"] { color: rgb(255, 0, 0) } '
            'li input[type="radio"] { color: rgb(0, 0, 255) }',
      );
      expect(doc.styleOfId('a').color, 0xFFFF0000);
      expect(doc.styleOfId('b').color, 0xFFFF0000);
      expect(doc.styleOfId('c').color, 0xFF0000FF);
      doc.arena.setAttribute(
        doc.byId('b'),
        doc.arena.atoms.intern('type'),
        'radio',
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('b').color, 0xFF0000FF);
    },
  );
}
