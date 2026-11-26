import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  String? valueOf(StyledDocument doc, String id) {
    final style = doc.styleOfId(id);
    if (style.kindOf(Prop.perspectiveOrigin) != ValueKind.atom) return null;
    return doc.arena.atoms.resolve(style.rawAtom(Prop.perspectiveOrigin));
  }

  test('perspective-origin keeps its words, is not inherited, and a value '
      'that is not a position is dropped', () {
    final doc = StyledDocument(
      '<div id="a"><p id="b">x</p></div><div id="c"></div><div id="d"></div>'
      '<div id="e"></div>',
      extraCss:
          '#a { perspective-origin: left top } '
          '#c { perspective-origin: 25% 10px } '
          '#d { perspective-origin: bottom } '
          '#e { perspective-origin: 5px 5px 5px }',
    );
    expect(valueOf(doc, 'a'), 'left top');
    expect(valueOf(doc, 'b'), isNull);
    expect(valueOf(doc, 'c'), '25% 10px');
    expect(valueOf(doc, 'd'), 'bottom');
    expect(valueOf(doc, 'e'), isNull);
  });
}
