import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test(
    'an element showing focus is outlined as Chrome outlines it: auto, '
    '1px, in the focus ring colour, checkboxes set it 2px out and links 1px',
    () {
      final doc = StyledDocument(
        '<button id=b>b</button><input id=i><input id=c type=checkbox>'
        '<div id=d style="outline-color:red">d</div><a id=a href="#">a</a>',
      );
      final arena = doc.arena..clearDirty();
      for (final id in ['b', 'i', 'c', 'd', 'a']) {
        arena.stateFlags[doc.byId(id)] |=
            StateFlags.focus | StateFlags.focusVisible;
        arena.markDirty(doc.byId(id), DirtyFlags.style);
      }
      doc.engine.resolveDirty();
      final button = doc.styleOfId('b');
      expect(button.keywordOf(Prop.outlineStyle), Kw.auto);
      expect(button.pxOf(Prop.outlineWidth), 1);
      expect(button.numberOf(Prop.outlineColor).toInt(), 0xFF101010);
      expect(button.pxOf(Prop.outlineOffset), 0);
      expect(doc.styleOfId('i').pxOf(Prop.outlineOffset), 0);
      expect(doc.styleOfId('c').pxOf(Prop.outlineOffset), 2);
      expect(
        doc.styleOfId('d').numberOf(Prop.outlineColor).toInt(),
        0xFFFF0000,
      );
      expect(doc.styleOfId('a').pxOf(Prop.outlineOffset), 1);
    },
  );
}
