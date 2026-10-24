import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart' as harness;
import 'package:flutter_test/flutter_test.dart';

FluffyDocument layoutHtml(String html, {String css = ''}) =>
    harness.layoutHtml('<!doctype html>$html', css: css);

List<String> tabOrder(FluffyDocument doc, {bool backwards = false}) {
  final controller = InteractionController(doc);
  final visited = <String>[];
  for (var step = 0; step < 20; step++) {
    controller.keyDown('Tab', shift: backwards);
    final node = controller.focused;
    if (node == DocumentArena.noNode) break;
    visited.add(
      doc.arena.attribute(node, Atoms.idAttr) ?? doc.arena.atoms.resolve(node),
    );
  }
  return visited;
}

const _shadowPage =
    '<input id="a"><div id="host"><template shadowrootmode="open">'
    '<input id="s1"><slot></slot><input id="s2"></template>'
    '<input id="slotted"></div><input id="z">';

void main() {
  group('tab order', () {
    test('plain controls and links go in tree order', () {
      final doc = layoutHtml(
        '<input id="a"><span id="s">x</span><a id="l" href="#">l</a>'
        '<button id="b">b</button><div id="t" tabindex="0">t</div>',
      );
      expect(tabOrder(doc), ['a', 'l', 'b', 't']);
    });

    test('Tab walks through a shadow root and its slotted content', () {
      final doc = layoutHtml(_shadowPage);
      expect(tabOrder(doc), ['a', 's1', 'slotted', 's2', 'z']);
    });

    test('Shift+Tab walks the same order backwards', () {
      final doc = layoutHtml(_shadowPage);
      expect(tabOrder(doc, backwards: true), ['z', 's2', 'slotted', 's1', 'a']);
    });

    test('positive tabindex comes first, negative is skipped', () {
      final doc = layoutHtml(
        '<input id="a"><input id="b" tabindex="2"><input id="c" tabindex="1">'
        '<input id="d" tabindex="-1">',
      );
      expect(tabOrder(doc), ['c', 'b', 'a']);
    });

    test('disabled and hidden controls are skipped', () {
      final doc = layoutHtml(
        '<input id="a" disabled><input id="b">'
        '<div style="display:none"><input id="c"></div>',
      );
      expect(tabOrder(doc), ['b']);
    });

    test('a host that delegates focus is not a stop of its own', () {
      final doc = layoutHtml(
        '<div id="host" tabindex="0"><template shadowrootmode="open" '
        'shadowrootdelegatesfocus><input id="in"></template></div>'
        '<div id="plain" tabindex="0"></div>',
      );
      expect(tabOrder(doc), ['in', 'plain']);
    });
  });

  group('focus delegation', () {
    const delegating =
        '<div id="host"><template shadowrootmode="open" '
        'shadowrootdelegatesfocus><style>div { display: block; height: 20px }'
        '</style><div id="pad">pad</div><input id="first"><input id="second">'
        '</template></div>';

    test('focusing the host focuses its first focusable part', () {
      final doc = layoutHtml(delegating);
      final controller = InteractionController(doc);
      controller.focusNode(doc.byId('host'));
      final first = doc.arena.elementById(doc.arena.atoms.intern('first'));
      expect(controller.focused, first);
    });

    test('without delegatesFocus the host takes no focus', () {
      final doc = layoutHtml(
        delegating.replaceFirst(' shadowrootdelegatesfocus', ''),
      );
      final controller = InteractionController(doc);
      controller.focusNode(doc.byId('host'));
      expect(controller.focused, DocumentArena.noNode);
    });

    test('a click on inert shadow content moves focus inside', () {
      final doc = layoutHtml(delegating);
      final controller = InteractionController(doc);
      controller.pointerDown(5, 5, 0);
      final first = doc.arena.elementById(doc.arena.atoms.intern('first'));
      expect(controller.focused, first);
    });

    test('a focusable part inside the host takes focus itself', () {
      final doc = layoutHtml(delegating);
      final controller = InteractionController(doc);
      final second = doc.arena.elementById(doc.arena.atoms.intern('second'));
      controller.focusNode(second);
      expect(controller.focused, second);
    });

    test('the delegate may sit in a nested delegating host', () {
      final doc = layoutHtml(
        '<div id="outer"><template shadowrootmode="open" '
        'shadowrootdelegatesfocus><div id="mid"><template '
        'shadowrootmode="open" shadowrootdelegatesfocus>'
        '<input id="deep"></template></div></template></div>',
      );
      final controller = InteractionController(doc);
      controller.focusNode(doc.byId('outer'));
      final deep = doc.arena.elementById(doc.arena.atoms.intern('deep'));
      expect(controller.focused, deep);
    });
  });
}
