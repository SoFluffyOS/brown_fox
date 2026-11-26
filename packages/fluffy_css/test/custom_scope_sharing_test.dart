import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  group('styles whose rules declare custom properties are shared', () {
    test('siblings under one scope share one computed style', () {
      final items = [
        for (var index = 0; index < 50; index++) '<li class="item">x</li>',
      ].join();
      final doc = StyledDocument(
        '<ul id="list">$items</ul>',
        extraCss:
            '*, ::before { --gap: 2px; --tone: red } '
            '.item { --pad: var(--gap); padding-left: var(--pad); '
            'color: var(--tone) }',
      );
      doc.engine.stats.reset();
      doc.engine.resolveAll();
      final list = doc.byId('list');
      var item = doc.arena.firstChildIdx[list];
      final first = doc.arena.styleId[item];
      while (item != DocumentArena.noNode) {
        expect(doc.arena.styleId[item], first);
        expect(doc.styleOf(item).pxOf(Prop.paddingLeft), 2);
        expect(doc.engine.customPropertyOf(item, '--pad'), '2px');
        item = doc.arena.nextSiblingIdx[item];
      }
      expect(doc.engine.stats.styleShares, greaterThan(45));
    });

    test('equal parent styles with different scopes are not shared', () {
      final doc = StyledDocument(
        '<div id="a"><p id="pa" class="k">a</p></div>'
        '<div id="b"><p id="pb" class="k">b</p></div>',
        extraCss:
            '#a { --c: red; --w: 3px } #b { --c: blue; --w: 5px } '
            '.k { color: var(--c); margin-left: var(--w); --own: 1 }',
      );
      expect(doc.styleOfId('a').color, doc.styleOfId('b').color);
      expect(doc.styleOfId('pa').color, 0xFFFF0000);
      expect(doc.styleOfId('pb').color, 0xFF0000FF);
      expect(doc.styleOfId('pa').pxOf(Prop.marginLeft), 3);
      expect(doc.styleOfId('pb').pxOf(Prop.marginLeft), 5);
      expect(doc.engine.customPropertyOf(doc.byId('pb'), '--c'), 'blue');
    });

    test('an inline custom property reaches only its own subtree', () {
      final doc = StyledDocument(
        '<div class="box" id="one" style="--size: 7px"><i id="i1"></i></div>'
        '<div class="box" id="two"><i id="i2"></i></div>',
        extraCss:
            ':root { --size: 1px } .box { --x: 0 } '
            'i { margin-left: var(--size) }',
      );
      expect(doc.styleOfId('i1').pxOf(Prop.marginLeft), 7);
      expect(doc.styleOfId('i2').pxOf(Prop.marginLeft), 1);
    });

    test('a declaration that resolves differently is expanded each way', () {
      final doc = StyledDocument(
        '<div id="a"><p id="pa">a</p></div><div id="b"><p id="pb">b</p></div>',
        extraCss:
            '#a { --m: 4px 8px } #b { --m: 6px } '
            'p { margin: var(--m) }',
      );
      expect(doc.styleOfId('pa').pxOf(Prop.marginTop), 4);
      expect(doc.styleOfId('pa').pxOf(Prop.marginLeft), 8);
      expect(doc.styleOfId('pb').pxOf(Prop.marginTop), 6);
      expect(doc.styleOfId('pb').pxOf(Prop.marginLeft), 6);
    });
  });
}
