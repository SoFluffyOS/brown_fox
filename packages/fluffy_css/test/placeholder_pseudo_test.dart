import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('a text field has the user-agent placeholder colour', () {
    final doc = StyledDocument(
      '<input id="a" placeholder="x" style="color: blue">'
      '<textarea id="t" placeholder="y"></textarea>'
      '<input id="n"><div id="d" placeholder="z"></div>',
    );
    expect(doc.engine.placeholderOf(doc.byId('a'))?.style.color, 0xFF757575);
    expect(doc.engine.placeholderOf(doc.byId('t'))?.style.color, 0xFF757575);
    expect(doc.engine.placeholderOf(doc.byId('n')), isNull);
    expect(doc.engine.placeholderOf(doc.byId('d')), isNull);
  });

  test('a placeholder given later is styled when the attribute arrives', () {
    final doc = StyledDocument(
      '<input id="a">',
      extraCss: '::placeholder { color: red }',
    );
    expect(doc.engine.placeholderOf(doc.byId('a')), isNull);
    doc.arena.setAttribute(
      doc.byId('a'),
      doc.arena.atoms.intern('placeholder'),
      'hint',
    );
    doc.engine.resolveDirty();
    expect(doc.engine.placeholderOf(doc.byId('a'))?.style.color, 0xFFFF0000);
  });

  test('::placeholder rules style the hint and not the field', () {
    final doc = StyledDocument(
      '<input id="a" placeholder="x"><input id="b" class="v" placeholder="y">',
      extraCss:
          '#a::placeholder { color: red; font-style: italic; opacity: .5 }'
          ' .v::-webkit-input-placeholder { color: green }',
    );
    final a = doc.engine.placeholderOf(doc.byId('a'));
    expect(a?.style.color, 0xFFFF0000);
    expect(a?.style.opacity, 0.5);
    expect(doc.engine.placeholderOf(doc.byId('b'))?.style.color, 0xFF008000);
    expect(doc.styleOfId('a').color, isNot(0xFFFF0000));
  });

  test('a placeholder inherits from its field where the rules leave it', () {
    final doc = StyledDocument(
      '<input id="a" placeholder="x" style="font-size: 20px">',
      extraCss: '::placeholder { letter-spacing: 3px }',
    );
    final hint = doc.engine.placeholderOf(doc.byId('a'));
    expect(hint?.style.fontSize, 20);
    expect(hint?.style.color, 0xFF757575);
  });
}
