import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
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
          '#t { position: absolute; top: anchor(--tip bottom); '
          'left: calc(anchor(center) - 4px); '
          'width: anchor-size(width); height: 10px } '
          '#v { position: absolute; top: bogus(1px); '
          'width: anchor-size(--a height, 20px) }',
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

  test('the order fallbacks are tried in, from the longhand or the '
      'position-try shorthand', () {
    final doc = StyledDocument(
      '<div id="t"></div><div id="u"></div><div id="v"></div>',
      extraCss:
          '#t { position-try-order: most-width } '
          '#u { position-try: most-block-size flip-block, --x } '
          '#v { position-try-order: most-height; position-try: --y }',
    );
    String text(String id, int prop) =>
        doc.arena.atoms.resolve(doc.styleOfId(id).rawAtom(prop));
    expect(text('t', Prop.positionTryOrder), 'most-width');
    expect(text('u', Prop.positionTryOrder), 'most-block-size');
    expect(text('u', Prop.positionTryFallbacks), 'flip-block, --x');
    // The shorthand resets the order it does not name.
    expect(doc.styleOfId('v').rawAtom(Prop.positionTryOrder), -1);
    expect(text('v', Prop.positionTryFallbacks), '--y');
  });

  test('anchor-center aligns a box itself, not the items of a box', () {
    final doc = StyledDocument(
      '<div id="t"></div><div id="g"></div>',
      extraCss:
          '#t { justify-self: anchor-center; align-self: anchor-center } '
          '#g { justify-items: anchor-center; align-items: anchor-center }',
    );
    final t = doc.styleOfId('t');
    final g = doc.styleOfId('g');
    expect(t.keywordOf(Prop.justifySelf), Kw.anchorCenter);
    expect(t.keywordOf(Prop.alignSelf), Kw.anchorCenter);
    // As in Chrome, which keeps the items' alignment as it was.
    expect(g.keywordOf(Prop.justifyItems), Kw.normal);
    expect(g.keywordOf(Prop.alignItems), Kw.normal);
  });

  test('margins, min and max sizes and shorthands may hold anchor-size()', () {
    final doc = StyledDocument(
      '<div id="t"></div><div id="u"></div>',
      extraCss:
          '#t { position: absolute; min-width: anchor-size(width); '
          'max-height: anchor-size(--a height, 30px); margin-left: '
          'calc(anchor-size(width) / 2) } '
          '#u { position: absolute; margin: anchor-size(height) 4px; '
          'inset: anchor(--a bottom) auto auto anchor(--a left) }',
    );
    final t = doc.styleOfId('t');
    for (final prop in [Prop.minWidth, Prop.maxHeight, Prop.marginLeft]) {
      expect(t.kindOf(prop), ValueKind.atom);
    }
    final u = doc.styleOfId('u');
    expect(
      doc.arena.atoms.resolve(u.rawAtom(Prop.marginTop)),
      'anchor-size(height)',
    );
    expect(u.kindOf(Prop.marginRight), ValueKind.length);
    expect(doc.arena.atoms.resolve(u.rawAtom(Prop.top)), 'anchor(--a bottom)');
    expect(u.kindOf(Prop.right), ValueKind.auto);
    expect(doc.arena.atoms.resolve(u.rawAtom(Prop.left)), 'anchor(--a left)');
  });

  test('in a box that is not absolutely positioned they come to their '
      'fallbacks', () {
    final doc = StyledDocument(
      '<div id="r"></div><div id="n"></div>',
      extraCss:
          '#r { position: relative; top: anchor(--a bottom, 3px); '
          'width: calc(anchor-size(--a width, 12px) + 1px); '
          'min-height: anchor-size(height, 5px) } '
          '#n { width: anchor-size(--a width); '
          'margin-left: anchor-size(--a width, 11px) }',
    );
    final r = doc.styleOfId('r');
    expect(r.kindOf(Prop.top), ValueKind.length);
    expect(r.pxOf(Prop.top), 3);
    expect(r.pxOf(Prop.width), 13);
    expect(r.pxOf(Prop.minHeight), 5);
    final n = doc.styleOfId('n');
    expect(n.kindOf(Prop.width), ValueKind.auto);
    expect(n.pxOf(Prop.marginLeft), 11);
  });

  test('position-visibility is kept as written', () {
    final doc = StyledDocument(
      '<div id="t"></div><div id="u"></div>',
      extraCss: '#t { position-visibility: no-overflow }',
    );
    expect(
      doc.arena.atoms.resolve(
        doc.styleOfId('t').rawAtom(Prop.positionVisibility),
      ),
      'no-overflow',
    );
    expect(doc.styleOfId('u').rawAtom(Prop.positionVisibility), -1);
  });

  test('@position-try drops !important declarations and keeps var() for '
      'the box that tries the rule', () {
    final doc = StyledDocument(
      '<div id="t"></div>',
      extraCss:
          '@position-try --x { top: 1px !important; left: var(--l); '
          'margin: var(--m, 2px) } #t { --l: 7px }',
    );
    final rule = doc.engine.positionTry['--x'] ?? const <Declaration>[];
    expect(rule.where((declaration) => declaration.prop == Prop.top), isEmpty);
    final deferred = rule.where(
      (declaration) => declaration.kind == DeclarationKind.deferred,
    );
    final node = doc.byId('t');
    final values = {
      for (final declaration in deferred)
        for (final longhand
            in doc.engine.resolveDeferred(node, declaration) ?? const [])
          longhand.prop: longhand.value,
    };
    expect(values[Prop.left]?.px, 7);
    expect(values[Prop.marginBottom]?.px, 2);
  });
}
