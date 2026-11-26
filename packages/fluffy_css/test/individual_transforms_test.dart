import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('translate, rotate and scale keep their text, and none is none', () {
    final doc = StyledDocument(
      '<div id="a"></div><div id="b"></div>',
      extraCss:
          '#a { translate: 10px  calc(50% - 2px); rotate: 45deg; scale: 2 } '
          '#b { translate: none; rotate: none; scale: none }',
    );
    final a = doc.styleOfId('a');
    String raw(int prop) => doc.arena.atoms.resolve(a.rawAtom(prop));
    expect(raw(Prop.translate), '10px calc(50% - 2px)');
    expect(raw(Prop.rotate), '45deg');
    expect(raw(Prop.scale), '2');
    final b = doc.styleOfId('b');
    expect(b.isNone(Prop.translate), isTrue);
    expect(b.rawAtom(Prop.rotate), lessThan(0));
    expect(b.rawAtom(Prop.scale), lessThan(0));
  });
}
