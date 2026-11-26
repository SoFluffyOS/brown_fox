import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// `#outer` hosts a shadow tree holding `<x-inner id="inner">`, which hosts a
/// second tree with the parts under test.
final class NestedShadowDoc {
  NestedShadowDoc({
    required String outerHtml,
    required String innerHtml,
    String documentCss = '',
    String outerCss = '',
    String innerCss = '',
  }) {
    doc = StyledDocument('<div id="outer"></div>', extraCss: documentCss);
    final arena = doc.arena;
    outerRoot = arena.shadow.attach(doc.byId('outer'));
    HtmlParser(arena).parseFragment(StringSourceText(outerHtml), outerRoot);
    final inner = arena.elementById(arena.atoms.intern('inner'));
    innerRoot = arena.shadow.attach(inner);
    HtmlParser(arena).parseFragment(StringSourceText(innerHtml), innerRoot);
    if (outerCss.isNotEmpty) {
      doc.engine.addAuthorSheet(outerCss, scope: outerRoot);
    }
    if (innerCss.isNotEmpty) {
      doc.engine.addAuthorSheet(innerCss, scope: innerRoot);
    }
    doc.engine.resolveAll();
  }

  late final StyledDocument doc;
  late final int outerRoot;
  late final int innerRoot;

  ComputedStyle style(String id) {
    final arena = doc.arena;
    return doc.engine.styleOf(arena.elementById(arena.atoms.intern(id)));
  }
}

void main() {
  group('::part()', () {
    test('a document rule styles a part of the host', () {
      final doc = StyledDocument(
        '<div id="host"></div>',
        extraCss: 'x-card::part(label), #host::part(label) { color: #00ff00 }',
      );
      final arena = doc.arena;
      final root = arena.shadow.attach(doc.byId('host'));
      HtmlParser(arena).parseFragment(
        const StringSourceText(
          '<p id="a" part="label">a</p><p id="b" part="other">b</p>'
          '<p id="c">c</p>',
        ),
        root,
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('a').color, 0xFF00FF00);
      expect(doc.styleOfId('b').color, isNot(0xFF00FF00));
      expect(doc.styleOfId('c').color, isNot(0xFF00FF00));
    });

    test('every name inside the parentheses must be listed', () {
      final doc = StyledDocument(
        '<div id="host"></div>',
        extraCss: '#host::part(a b) { color: #00ff00 }',
      );
      final arena = doc.arena;
      final root = arena.shadow.attach(doc.byId('host'));
      HtmlParser(arena).parseFragment(
        const StringSourceText(
          '<p id="both" part="b  c a">x</p><p id="one" part="a">x</p>',
        ),
        root,
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('both').color, 0xFF00FF00);
      expect(doc.styleOfId('one').color, isNot(0xFF00FF00));
    });

    test('a part rule of the page beats the shadow tree own rule', () {
      final doc = StyledDocument(
        '<div id="host"></div>',
        extraCss: '#host::part(label) { color: #00ff00 }',
      );
      final arena = doc.arena;
      final root = arena.shadow.attach(doc.byId('host'));
      HtmlParser(
        arena,
      ).parseFragment(
        const StringSourceText('<p id="a" part="label">x</p>'),
        root,
      );
      doc.engine.addAuthorSheet('p { color: #ff0000 }', scope: root);
      doc.engine.resolveAll();
      expect(doc.styleOfId('a').color, 0xFF00FF00);
    });

    test('pseudo-classes after ::part apply to the part', () {
      final doc = StyledDocument(
        '<div id="host"></div>',
        extraCss: '#host::part(label):hover { color: #00ff00 }',
      );
      final arena = doc.arena;
      final root = arena.shadow.attach(doc.byId('host'));
      HtmlParser(
        arena,
      ).parseFragment(
        const StringSourceText('<p id="a" part="label">x</p>'),
        root,
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('a').color, isNot(0xFF00FF00));
      final part = arena.elementById(arena.atoms.intern('a'));
      arena.stateFlags[part] |= StateFlags.hover;
      arena.markDirty(part, DirtyFlags.style);
      doc.engine.resolveDirty();
      expect(doc.styleOfId('a').color, 0xFF00FF00);
    });

    test('the host selector is matched against the host', () {
      final doc = StyledDocument(
        '<div id="one" class="on"></div><div id="two"></div>',
        extraCss: '.on::part(label) { color: #00ff00 }',
      );
      final arena = doc.arena;
      for (final id in ['one', 'two']) {
        final root = arena.shadow.attach(doc.byId(id));
        HtmlParser(arena).parseFragment(
          StringSourceText('<p id="$id-p" part="label">x</p>'),
          root,
        );
      }
      doc.engine.resolveAll();
      expect(doc.styleOfId('one-p').color, 0xFF00FF00);
      expect(doc.styleOfId('two-p').color, isNot(0xFF00FF00));
    });

    test('changing the part attribute restyles the element', () {
      final doc = StyledDocument(
        '<div id="host"></div>',
        extraCss: '#host::part(label) { color: #00ff00 }',
      );
      final arena = doc.arena;
      final root = arena.shadow.attach(doc.byId('host'));
      HtmlParser(
        arena,
      ).parseFragment(const StringSourceText('<p id="a">x</p>'), root);
      doc.engine.resolveAll();
      final part = arena.elementById(arena.atoms.intern('a'));
      expect(doc.engine.styleOf(part).color, isNot(0xFF00FF00));
      arena.setAttribute(part, arena.atoms.intern('part'), 'label');
      doc.engine.resolveDirty();
      expect(doc.engine.styleOf(part).color, 0xFF00FF00);
    });

    test('a part of a nested tree is reached only through exportparts', () {
      final plain = NestedShadowDoc(
        outerHtml: '<x-inner id="inner"></x-inner>',
        innerHtml: '<p id="deep" part="label">x</p>',
        documentCss: '#outer::part(label) { color: #00ff00 }',
      );
      expect(plain.style('deep').color, isNot(0xFF00FF00));
      final exported = NestedShadowDoc(
        outerHtml: '<x-inner id="inner" exportparts="label"></x-inner>',
        innerHtml: '<p id="deep" part="label">x</p>',
        documentCss: '#outer::part(label) { color: #00ff00 }',
      );
      expect(exported.style('deep').color, 0xFF00FF00);
    });

    test('exportparts can rename a part', () {
      final nested = NestedShadowDoc(
        outerHtml:
            '<x-inner id="inner" exportparts="label:title, other"></x-inner>',
        innerHtml: '<p id="deep" part="label">x</p>',
        documentCss: '#outer::part(title) { color: #00ff00 }',
      );
      expect(nested.style('deep').color, 0xFF00FF00);
    });

    test('the middle tree reaches the inner part without exporting', () {
      final nested = NestedShadowDoc(
        outerHtml: '<x-inner id="inner"></x-inner>',
        innerHtml: '<p id="deep" part="label">x</p>',
        outerCss: 'x-inner::part(label) { color: #00ff00 }',
      );
      expect(nested.style('deep').color, 0xFF00FF00);
    });
  });
}
