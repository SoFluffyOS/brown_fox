import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('@font-feature-values names feature numbers by family', () {
    final sheet = StyleSheetParser(AtomTable()).parse(
      '@font-feature-values "Inter", Other {'
      ' @styleset { disambiguation: 2; pair: 3 5 }'
      ' @character-variant { alt-a: 1 2 } }',
    );
    expect(sheet.fontFeatureValues['inter'], {
      'styleset:disambiguation': [2],
      'styleset:pair': [3, 5],
      'character-variant:alt-a': [1, 2],
    });
    expect(sheet.fontFeatureValues['other']?['styleset:pair'], [3, 5]);
  });

  test('font-variant-alternates is inherited as written', () {
    final doc = StyledDocument(
      '<div id="a"><p id="t">x</p></div>',
      extraCss: '#a { font-variant-alternates: styleset(disambiguation) }',
    );
    final atom = doc.styleOfId('t').rawAtom(Prop.fontVariantAlternates);
    expect(doc.arena.atoms.resolve(atom), 'styleset(disambiguation)');
  });
}
