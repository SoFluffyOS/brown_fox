import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// A document whose `#host` has a shadow tree made of [shadowHtml] styled by
/// [shadowCss], with document rules in [documentCss].
final class ShadowDoc {
  ShadowDoc({
    required String light,
    required this.shadowHtml,
    String shadowCss = '',
    String documentCss = '',
  }) {
    doc = StyledDocument(
      '<div id="host">$light</div>',
      extraCss: documentCss,
    );
    final arena = doc.arena;
    final host = doc.byId('host');
    root = arena.shadow.attach(host);
    HtmlParser(arena).parseFragment(StringSourceText(shadowHtml), root);
    if (shadowCss.isNotEmpty) doc.engine.addAuthorSheet(shadowCss, scope: root);
    doc.engine.resolveAll();
  }

  late final StyledDocument doc;
  late final int root;
  final String shadowHtml;

  ComputedStyle style(String id) => doc.styleOfId(id);
}

void main() {
  group('shadow tree styling', () {
    test(
      'shadow rules style the shadow tree, document rules do not reach in',
      () {
        final s = ShadowDoc(
          light: '',
          shadowHtml: '<p id="in">x</p>',
          shadowCss: 'p { color: #00ff00 }',
          documentCss: 'p { color: #ff0000 }',
        );
        expect(s.style('in').color, 0xFF00FF00);
      },
    );

    test('shadow rules do not reach the light tree', () {
      final s = ShadowDoc(
        light: '<p id="out">x</p>',
        shadowHtml: '<slot></slot>',
        shadowCss: 'p { color: #00ff00 }',
      );
      expect(s.style('out').color, isNot(0xFF00FF00));
    });

    test('inheritance flows from the host through the shadow tree', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<span id="in">x</span>',
        documentCss: '#host { color: #123456 }',
      );
      expect(s.style('in').color, 0xFF123456);
    });

    test('slotted nodes inherit from their slot parent, not their host', () {
      final s = ShadowDoc(
        light: '<span id="light">x</span>',
        shadowHtml: '<div style="color:#abcdef"><slot></slot></div>',
      );
      expect(s.style('light').color, 0xFFABCDEF);
    });

    test(':host styles the host and loses to document rules', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<i></i>',
        shadowCss: ':host { color: #00ff00; padding-top: 7px }',
        documentCss: '#host { color: #ff0000 }',
      );
      final host = s.style('host');
      expect(host.color, 0xFFFF0000);
      expect(host.pxOf(Prop.paddingTop), 7);
    });

    test(':host() takes a selector for the host', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<i></i>',
        shadowCss:
            ':host(.on) { padding-top: 5px } :host(.off) { padding-top: 9px }',
        documentCss: '',
      );
      s.doc.arena.setAttribute(
        s.doc.byId('host'),
        s.doc.arena.atoms.intern('class'),
        'on',
      );
      s.doc.engine.resolveAll();
      expect(s.style('host').pxOf(Prop.paddingTop), 5);
    });

    test(':host-context() looks at the host and its ancestors', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<i></i>',
        shadowCss: ':host-context(body) { padding-top: 6px }',
      );
      expect(s.style('host').pxOf(Prop.paddingTop), 6);
    });

    test(':host works as an ancestor in a shadow selector', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<b id="a">x</b>',
        shadowCss: ':host b { color: #010203 } b { padding-top: 3px }',
      );
      expect(s.style('a').color, 0xFF010203);
      expect(s.style('a').pxOf(Prop.paddingTop), 3);
    });

    test('::slotted() styles assigned light nodes', () {
      final s = ShadowDoc(
        light: '<p id="a" class="x">a</p><p id="b">b</p>',
        shadowHtml: '<slot></slot>',
        shadowCss: '::slotted(.x) { color: #112233 }',
      );
      expect(s.style('a').color, 0xFF112233);
      expect(s.style('b').color, isNot(0xFF112233));
    });

    test('document rules beat ::slotted() rules', () {
      final s = ShadowDoc(
        light: '<p id="a">a</p>',
        shadowHtml: '<slot></slot>',
        shadowCss: '::slotted(p) { color: #112233 }',
        documentCss: 'p { color: #445566 }',
      );
      expect(s.style('a').color, 0xFF445566);
    });

    test('slots generate no box of their own', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<slot id="s"></slot>',
      );
      expect(s.style('s').display, Kw.contents);
    });

    test('changing a slotted node restyles it through the slot', () {
      final s = ShadowDoc(
        light: '<p id="a">a</p>',
        shadowHtml: '<slot></slot>',
        shadowCss: '::slotted(.x) { color: #112233 }',
      );
      final arena = s.doc.arena;
      arena.setAttribute(s.doc.byId('a'), arena.atoms.intern('class'), 'x');
      expect(s.doc.engine.resolveDirty(), isTrue);
      expect(s.style('a').color, 0xFF112233);
    });

    test('changing a node inside a shadow tree restyles it', () {
      final s = ShadowDoc(
        light: '',
        shadowHtml: '<p id="in">x</p>',
        shadowCss: '.on { color: #0a0b0c }',
      );
      final arena = s.doc.arena;
      final node = arena.elementById(arena.atoms.intern('in'));
      arena.setAttribute(node, arena.atoms.intern('class'), 'on');
      expect(s.doc.engine.resolveDirty(), isTrue);
      expect(s.style('in').color, 0xFF0A0B0C);
    });
  });
}
