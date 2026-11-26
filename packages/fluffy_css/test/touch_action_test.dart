import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  String valueOf(StyledDocument doc, String id) {
    final style = doc.styleOfId(id);
    if (style.isAuto(Prop.touchAction)) return 'auto';
    return doc.arena.atoms.resolve(style.rawAtom(Prop.touchAction));
  }

  test(
    'touch-action keeps its words in a fixed order and is not inherited',
    () {
      final doc = StyledDocument(
        '<div id="a"><p id="b">x</p></div><div id="c"></div><div id="d"></div>'
        '<div id="e"></div><div id="f"></div>',
        extraCss:
            '#a { touch-action: pan-y pan-x } #c { touch-action: none } '
            '#d { touch-action: pan-x pan-y pinch-zoom } '
            '#e { touch-action: manipulation } #f { touch-action: pan-x none }',
      );
      expect(valueOf(doc, 'a'), 'pan-x pan-y');
      expect(valueOf(doc, 'b'), 'auto');
      expect(valueOf(doc, 'c'), 'none');
      expect(valueOf(doc, 'd'), 'pan-x pan-y pinch-zoom');
      expect(valueOf(doc, 'e'), 'manipulation');
      // Not a value, so the declaration is dropped.
      expect(valueOf(doc, 'f'), 'auto');
    },
  );
}
