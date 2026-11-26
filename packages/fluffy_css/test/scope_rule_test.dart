import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

const green = 0xFF00FF00;

void main() {
  group('@scope', () {
    test('rules reach elements below a scoping root only', () {
      final doc = StyledDocument(
        '<div class="card"><p id="in">x</p></div><p id="out">x</p>',
        extraCss: '@scope (.card) { p { color: #00ff00 } }',
      );
      expect(doc.styleOfId('in').color, green);
      expect(doc.styleOfId('out').color, isNot(green));
    });

    test('the root itself is not matched by a plain selector', () {
      final doc = StyledDocument(
        '<div class="card" id="top"><div class="card" id="nested">x</div></div>',
        extraCss: '@scope (.card) { .card { color: #00ff00 } }',
      );
      expect(doc.styleOfId('top').color, isNot(green));
      expect(doc.styleOfId('nested').color, green);
    });

    test(':scope and & name the root', () {
      final doc = StyledDocument(
        '<div class="card" id="a"><p id="b">x</p></div>',
        extraCss:
            '@scope (.card) { :scope { color: #00ff00 } & > p { width: 7px } }',
      );
      expect(doc.styleOfId('a').color, green);
      expect(doc.styleOfId('b').pxOf(Prop.width), 7);
    });

    test('a limit excludes itself and everything below it', () {
      final doc = StyledDocument(
        '<div class="card"><p id="a">x</p>'
        '<div class="inner"><p id="b">x</p><section id="c">x</section></div>'
        '</div>',
        extraCss: '@scope (.card) to (.inner) { * { color: #00ff00 } }',
      );
      expect(doc.styleOfId('a').color, green);
      expect(doc.styleOfId('b').color, isNot(green));
      expect(doc.styleOfId('c').color, isNot(green));
    });

    test('a limit outside the root does not matter', () {
      final doc = StyledDocument(
        '<div class="inner"><div class="card"><p id="a">x</p></div></div>',
        extraCss: '@scope (.card) to (.inner) { p { color: #00ff00 } }',
      );
      expect(doc.styleOfId('a').color, green);
    });

    test('the implied root adds no specificity', () {
      final doc = StyledDocument(
        '<div class="card"><p id="a">x</p></div>',
        extraCss:
            '@scope (.card) { p { color: #00ff00 } } p { color: #ff0000 }',
      );
      expect(doc.styleOfId('a').color, 0xFFFF0000);
    });

    test('a written :scope counts as a class', () {
      final doc = StyledDocument(
        '<div class="card"><p id="a">x</p></div>',
        extraCss:
            '@scope (.card) { :scope p { color: #00ff00 } } p { color: #f00 }',
      );
      expect(doc.styleOfId('a').color, green);
    });

    test('nested rules inside a scope stay scoped', () {
      final doc = StyledDocument(
        '<div class="card"><div><p id="in">x</p></div></div>'
        '<div><p id="out">x</p></div>',
        extraCss: '@scope (.card) { div { p { color: #00ff00 } } }',
      );
      expect(doc.styleOfId('in').color, green);
      expect(doc.styleOfId('out').color, isNot(green));
    });

    test('a scope inside a media query keeps both conditions', () {
      final doc = StyledDocument(
        '<div class="card"><p id="a">x</p></div>',
        extraCss:
            '@media (min-width: 100px) { @scope (.card) { p { color: #00ff00 } } }'
            '@media (min-width: 9000px) { @scope (.card) { p { width: 5px } } }',
      );
      expect(doc.styleOfId('a').color, green);
      expect(doc.styleOfId('a').pxOf(Prop.width), isNot(5));
    });

    test('rules after the block are not scoped', () {
      final doc = StyledDocument(
        '<div class="card"></div><p id="a">x</p>',
        extraCss: '@scope (.card) { p { width: 5px } } p { color: #00ff00 }',
      );
      expect(doc.styleOfId('a').color, green);
    });

    test('changing the class of the root restyles what is below', () {
      final doc = StyledDocument(
        '<div id="r"><p id="a">x</p></div>',
        extraCss: '@scope (.card) { p { color: #00ff00 } }',
      );
      final arena = doc.arena;
      expect(doc.styleOfId('a').color, isNot(green));
      arena.setAttribute(doc.byId('r'), Atoms.classAttr, 'card');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('a').color, green);
    });

    test('several roots and limits in lists', () {
      final doc = StyledDocument(
        '<div class="a"><p id="x">x</p></div><div class="b"><p id="y">x</p>'
        '<div class="c"><p id="z">x</p></div></div>',
        extraCss: '@scope (.a, .b) to (.c, .d) { p { color: #00ff00 } }',
      );
      expect(doc.styleOfId('x').color, green);
      expect(doc.styleOfId('y').color, green);
      expect(doc.styleOfId('z').color, isNot(green));
    });
  });
}
