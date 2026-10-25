import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  test('anchor names, the default anchor, the area and the fallbacks are '
      'kept as written for layout', () {
    final doc = StyledDocument(
      '<div id="a"></div><div id="t"></div><div id="u"></div>',
      extraCss:
          '#a { anchor-name: --tip, --menu } '
          '#t { position: absolute; position-anchor: --tip; '
          'position-area: bottom span-right; '
          'position-try-fallbacks: flip-block, --above } '
          '#u { position-try: most-height --below }',
    );
    String text(String id, int prop) =>
        doc.arena.atoms.resolve(doc.styleOfId(id).rawAtom(prop));
    expect(text('a', Prop.anchorName), '--tip, --menu');
    expect(text('t', Prop.positionAnchor), '--tip');
    expect(text('t', Prop.positionArea), 'bottom span-right');
    expect(text('t', Prop.positionTryFallbacks), 'flip-block, --above');
    expect(text('u', Prop.positionTryFallbacks), '--below');
    expect(doc.styleOfId('u').rawAtom(Prop.anchorName), -1);
  });

  test('insets and sizes may name an anchor, which layout resolves', () {
    final doc = StyledDocument(
      '<div id="t"></div><div id="v"></div>',
      extraCss:
          '#t { top: anchor(--tip bottom); left: calc(anchor(center) - 4px); '
          'width: anchor-size(width); height: 10px } '
          '#v { top: bogus(1px); width: anchor-size(--a height, 20px) }',
    );
    final style = doc.styleOfId('t');
    expect(style.kindOf(Prop.top), ValueKind.atom);
    expect(
      doc.arena.atoms.resolve(style.rawAtom(Prop.top)),
      'anchor(--tip bottom)',
    );
    expect(style.kindOf(Prop.left), ValueKind.atom);
    expect(style.kindOf(Prop.width), ValueKind.atom);
    expect(style.kindOf(Prop.height), ValueKind.length);
    final other = doc.styleOfId('v');
    expect(other.kindOf(Prop.top), ValueKind.auto);
    expect(other.kindOf(Prop.width), ValueKind.atom);
  });

  test('@position-try rules are kept by name with their declarations', () {
    final sheet = StyleSheetParser(AtomTable()).parse(
      '@position-try --above { top: auto; bottom: anchor(top); '
      'margin: 0 4px } @position-try nameless { top: 0 } a { color: red }',
    );
    expect(sheet.positionTry.keys, ['--above']);
    final props = [
      for (final declaration in sheet.positionTry['--above'] ?? const [])
        declaration.prop,
    ];
    expect(props, containsAll([Prop.top, Prop.bottom, Prop.marginLeft]));
    expect(sheet.rules, hasLength(1));
  });
}
