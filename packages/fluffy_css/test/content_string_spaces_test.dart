import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String before(StyledDocument doc, String id) =>
    doc.arena.textContent(doc.arena.pseudoOf(doc.byId(id), before: true));

// The spaces of a value were made one run wide inside its strings too, so
// `"\2605  "` lost the space the escape's own space was followed by.
void main() {
  test('a string in content keeps its spaces', () {
    final doc = StyledDocument(
      '<ol><li id="a">x</li></ol><p id="b">y</p><p id="c">z</p>',
      extraCss:
          r'li::marker { content: "\2605  " } '
          r'#b::before { content: "\2022  " } '
          r'#c::before { content: "a   b"   "  c" }',
    );
    expect(doc.engine.markerOf(doc.byId('a'))?.content, '★ ');
    expect(before(doc, 'b'), '• ');
    expect(before(doc, 'c'), 'a   b  c');
  });

  test('spaces outside strings still make one', () {
    final doc = StyledDocument(
      '<p id="a">x</p>',
      extraCss: '#a { quotes:   "a  b"\n   "c"  "d" "e" }',
    );
    final atom = doc.styleOfId('a').rawAtom(Prop.quotes);
    expect(doc.arena.atoms.resolve(atom), '"a  b" "c" "d" "e"');
  });
}
