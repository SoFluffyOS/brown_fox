import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _RecordingHost implements ScriptHost {
  final List<String> log = [];
  final Map<String, void Function(DomEvent)> handlers = {};
  late AtomTable atoms;

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}

  @override
  void invokeWindowListeners(DomEvent event) {}

  @override
  void invokeListeners(DomEvent event) {
    final name = atoms.resolve(event.type);
    log.add('$name@${event.currentTarget}');
    handlers[name]?.call(event);
  }
}

InteractionController controllerFor(
  FluffyDocument doc, {
  _RecordingHost? host,
}) {
  if (host != null) {
    host.atoms = doc.arena.atoms;
    doc.scripts = host;
  }
  return InteractionController(doc);
}

void main() {
  group('link hover', () {
    test('reports the address of the link the pointer moves onto', () {
      final doc = layoutHtml(
        '<a href="/one" style="display:block;height:20px">one</a>'
        '<a href="/two" style="display:block;height:20px"><b>two</b></a>'
        '<p style="margin:0;height:20px">plain</p>',
      );
      final seen = <String>[];
      final controller = InteractionController(doc)..onLinkHover = seen.add;
      controller.pointerMove(5, 5, 0);
      controller.pointerMove(6, 6, 0);
      controller.pointerMove(5, 25, 0);
      controller.pointerMove(5, 45, 0);
      controller.pointerMove(5, 5, 0);
      expect(seen, ['/one', '/two', '/one']);
    });
  });

  group('hit testing', () {
    test('finds the deepest box under the point', () {
      final doc = layoutHtml(
        '<div id="a" style="height:100px"><div id="b" style="margin:10px;height:30px"></div></div>',
      );
      final hits = InteractionController(doc);
      expect(hits.hitTest(50, 20, 0), doc.byId('b'));
      expect(hits.hitTest(5, 15, 0), doc.byId('a'));
      expect(hits.hitTest(5, 500, 0), isNot(doc.byId('a')));
    });

    test('later siblings and higher z-index win', () {
      final doc = layoutHtml(
        '<div id="a" style="position:absolute;left:0;top:0;width:50px;height:50px;z-index:2"></div>'
        '<div id="b" style="position:absolute;left:0;top:0;width:50px;height:50px;z-index:1"></div>',
      );
      expect(InteractionController(doc).hitTest(10, 10, 0), doc.byId('a'));
    });

    test('text hits report the inline element', () {
      final doc = layoutHtml(
        '<p id="p" style="margin:0">aaaa <a id="l" href="/x">link</a> bbbb</p>',
      );
      final hits = InteractionController(doc);
      expect(hits.hitTest(65, 5, 0), doc.byId('l'));
      expect(hits.hitTest(5, 5, 0), doc.byId('p'));
    });

    test('scrolling shifts the document under the pointer', () {
      final doc = layoutHtml(
        '<div id="a" style="height:500px"></div><div id="b" style="height:500px"></div>',
        height: 100,
      );
      expect(InteractionController(doc).hitTest(10, 10, 600), doc.byId('b'));
    });

    test('fixed elements ignore the scroll', () {
      final doc = layoutHtml(
        '<div style="height:1000px"></div><div id="f" style="position:fixed;top:0;left:0;width:50px;height:20px"></div>',
        height: 100,
      );
      expect(InteractionController(doc).hitTest(10, 10, 300), doc.byId('f'));
    });

    test('pointer-events none and hidden overflow are skipped', () {
      final doc = layoutHtml(
        '<div id="a" style="height:50px"><div id="b" style="height:50px;pointer-events:none"></div></div>'
        '<div id="c" style="height:20px;overflow:hidden"><div id="d" style="height:100px"></div></div>',
      );
      final hits = InteractionController(doc);
      expect(hits.hitTest(10, 10, 0), doc.byId('a'));
      expect(hits.hitTest(10, 60, 0), doc.byId('d'));
      expect(hits.hitTest(10, 90, 0), isNot(doc.byId('d')));
    });
  });

  group('hover and state', () {
    test('hover restyles elements through :hover rules', () {
      final doc = layoutHtml(
        '<div id="a" style="height:50px"></div>',
        css: '#a { color: black } #a:hover { color: red }',
      );
      final controller = InteractionController(doc);
      final a = doc.byId('a');
      expect(doc.styles.styleOf(a).color, 0xFF000000);
      controller.pointerMove(10, 10, 0);
      doc.pump(400, 600);
      expect(doc.styles.styleOf(a).color, 0xFFFF0000);
      controller.pointerLeave();
      doc.pump(400, 600);
      expect(doc.styles.styleOf(a).color, 0xFF000000);
    });

    test('moving over a child hovers its ancestors too', () {
      final doc = layoutHtml(
        '<div id="a" style="height:50px"><div id="b" style="height:20px"></div></div>',
        css: '#a:hover { background: red }',
      );
      InteractionController(doc).pointerMove(10, 10, 0);
      doc.pump(400, 600);
      expect(doc.styles.styleOf(doc.byId('a')).backgroundColor, 0xFFFF0000);
    });

    test('the cursor follows the style', () {
      final doc = layoutHtml('<a id="a" href="/x">link</a>');
      expect(InteractionController(doc).pointerMove(5, 5, 0), Kw.pointer);
    });

    test('a press restyles the pressed chain, not the page', () {
      final rows = StringBuffer('<button id="go">go</button><ul>');
      for (var index = 0; index < 300; index++) {
        rows.write('<li><span>item $index</span></li>');
      }
      rows.write('</ul>');
      final doc = layoutHtml(
        rows.toString(),
        css: '#go:active { background: red } li:hover { color: blue }',
      );
      final controller = InteractionController(doc);
      final button = doc.byId('go');
      final box = doc.layout.borderBoxInDocument(button);
      final stats = doc.styles.stats;
      controller.pointerMove(box.left + 2, box.top + 2, 0);
      doc.pump(800, 600);
      stats.reset();
      controller.pointerDown(box.left + 2, box.top + 2, 0);
      doc.pump(800, 600);
      expect(doc.styles.styleOf(button).backgroundColor, 0xFFFF0000);
      expect(stats.nodesStyled, lessThan(10));
      stats.reset();
      controller.pointerUp(box.left + 2, box.top + 2, 0);
      doc.pump(800, 600);
      expect(doc.styles.styleOf(button).backgroundColor, isNot(0xFFFF0000));
      expect(stats.nodesStyled, lessThan(10));
    });

    test('no restyle happens when no rule reads hover', () {
      final doc = layoutHtml(
        '<div id="a" style="height:50px"></div>',
        css: '#a { color: red }',
      );
      final controller = InteractionController(doc);
      controller.pointerMove(10, 10, 0);
      expect(doc.arena.pipelineDirtyMask & DirtyFlags.style, 0);
    });
  });

  group('events and default actions', () {
    test('click bubbles to listeners and respects preventDefault', () {
      final doc = layoutHtml(
        '<div id="a" style="height:50px"><span id="s" style="display:block;height:20px"></span></div>',
      );
      final host = _RecordingHost();
      final controller = controllerFor(doc, host: host);
      final s = doc.byId('s');
      final a = doc.byId('a');
      doc.arena.addEventListener(a, Atoms.click, 1);
      doc.arena.addEventListener(s, Atoms.click, 2);
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(host.log.where((e) => e.startsWith('click')).toList(), [
        'click@$s',
        'click@$a',
      ]);
    });

    test('stopPropagation ends the bubble', () {
      final doc = layoutHtml(
        '<div id="a" style="height:50px"><span id="s" style="display:block;height:20px"></span></div>',
      );
      final host = _RecordingHost();
      final controller = controllerFor(doc, host: host);
      host.handlers['click'] = (event) => event.propagationStopped = true;
      doc.arena.addEventListener(doc.byId('a'), Atoms.click, 1);
      doc.arena.addEventListener(doc.byId('s'), Atoms.click, 2);
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(host.log.where((e) => e.startsWith('click')).length, 1);
    });

    test('links navigate unless prevented', () {
      final doc = layoutHtml('<a id="l" href="/next">go</a>');
      final host = _RecordingHost();
      final visited = <String>[];
      final controller = controllerFor(doc, host: host)
        ..onNavigate = visited.add;
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(visited, ['/next']);
      host.handlers['click'] = (event) => event.defaultPrevented = true;
      doc.arena.addEventListener(doc.byId('l'), Atoms.click, 1);
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(visited.length, 1);
    });

    test('onLink receives the href and the target', () {
      final doc = layoutHtml('<a id="l" href="/next" target="_blank">go</a>');
      final links = <(String, String?)>[];
      final controller = InteractionController(doc)
        ..onLink = (href, target) => links.add((href, target));
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(links, [('/next', '_blank')]);
    });

    test('a followed link names its element while the host is told', () {
      final doc = layoutHtml(
        '<a id="l" href="/next" rel="noreferrer">go</a>',
      );
      final seen = <int>[];
      late final InteractionController controller;
      controller = InteractionController(doc)
        ..onLink = ((href, target) => seen.add(controller.followedLink))
        ..onBackgroundLink = ((href) => seen.add(controller.followedLink));
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      controller.pointerDown(5, 5, 1);
      controller.pointerUp(5, 5, 1);
      expect(seen, [doc.byId('l'), doc.byId('l')]);
      expect(controller.followedLink, DocumentArena.noNode);
    });

    test('a context menu on a link says what referrer policy it asks for', () {
      final doc = layoutHtml(
        '<a href="/a" rel="noopener noreferrer" style="display:block;height:20px">a</a>'
        '<a href="/b" referrerpolicy="Origin" style="display:block;height:20px">b</a>'
        '<a href="/c" style="display:block;height:20px"><b>c</b></a>'
        '<p style="margin:0">plain</p>',
      );
      final controller = InteractionController(doc);
      final targets = [
        for (final y in [5.0, 25.0, 45.0, 65.0])
          controller.contextMenuAt(5, y, 0),
      ];
      expect(
        [
          for (final target in targets)
            (target?.link, target?.linkReferrerPolicy),
        ],
        [
          ('/a', 'no-referrer'),
          ('/b', 'origin'),
          ('/c', null),
          (null, null),
        ],
      );
    });

    test('a submit button reports its form unless a script cancels it', () {
      final doc = layoutHtml(
        '<form id="f" action="/s" method="post">'
        '<input name="q" value="a b"><button id="b" name="go" value="1" '
        'style="display:block;height:20px">go</button></form>',
      );
      final host = _RecordingHost();
      final submitted = <(int, int)>[];
      final controller = controllerFor(doc, host: host)
        ..onFormSubmit = (form, submitter) => submitted.add((form, submitter));
      controller.clickNode(doc.byId('b'));
      expect(submitted, [(doc.byId('f'), doc.byId('b'))]);
      host.handlers['submit'] = (event) => event.defaultPrevented = true;
      doc.arena.addEventListener(doc.byId('f'), Atoms.submit, 1);
      controller.clickNode(doc.byId('b'));
      expect(submitted, hasLength(1));
    });

    test('checkboxes toggle and radios are exclusive', () {
      final doc = layoutHtml(
        '<form><input id="c" type="checkbox" style="display:block;margin:0">'
        '<input id="r1" type="radio" name="g" style="display:block;margin:0">'
        '<input id="r2" type="radio" name="g" checked style="display:block;margin:0"></form>',
      );
      final controller = InteractionController(doc);
      final c = doc.byId('c');
      final rect = doc.rect('c');
      controller.pointerDown(rect[0] + 3, rect[1] + 3, 0);
      controller.pointerUp(rect[0] + 3, rect[1] + 3, 0);
      expect(doc.arena.controls.isChecked(c), isTrue);
      controller.pointerDown(rect[0] + 3, rect[1] + 3, 0);
      controller.pointerUp(rect[0] + 3, rect[1] + 3, 0);
      expect(doc.arena.controls.isChecked(c), isFalse);
      final r1 = doc.rect('r1');
      controller.pointerDown(r1[0] + 3, r1[1] + 3, 0);
      controller.pointerUp(r1[0] + 3, r1[1] + 3, 0);
      expect(doc.arena.controls.isChecked(doc.byId('r1')), isTrue);
      expect(doc.arena.controls.isChecked(doc.byId('r2')), isFalse);
    });

    test('a click listener sees the new checked state and can undo it', () {
      final doc = layoutHtml(
        '<input id="c" type="checkbox"><input id="r1" type="radio" name="g">'
        '<input id="r2" type="radio" name="g" checked>',
      );
      final host = _RecordingHost();
      final seen = <String>[];
      final controller = controllerFor(doc, host: host);
      host.handlers['click'] = (event) {
        final node = event.currentTarget;
        seen.add('$node:${doc.arena.controls.isChecked(node)}');
        event.defaultPrevented = true;
      };
      doc.arena.addEventListener(doc.byId('c'), Atoms.click, 1);
      doc.arena.addEventListener(doc.byId('r1'), Atoms.click, 1);
      controller.clickNode(doc.byId('c'));
      controller.clickNode(doc.byId('r1'));
      expect(seen, ['${doc.byId('c')}:true', '${doc.byId('r1')}:true']);
      expect(doc.arena.controls.isChecked(doc.byId('c')), isFalse);
      expect(doc.arena.controls.isChecked(doc.byId('r1')), isFalse);
      expect(doc.arena.controls.isChecked(doc.byId('r2')), isTrue);
    });

    test('a toggled checkbox fires input then change', () {
      final doc = layoutHtml('<input id="c" type="checkbox">');
      final host = _RecordingHost();
      final controller = controllerFor(doc, host: host);
      final c = doc.byId('c');
      for (final type in [Atoms.click, Atoms.change, Atoms.input]) {
        doc.arena.addEventListener(c, type, 1);
      }
      controller.clickNode(c);
      expect(host.log, ['click@$c', 'input@$c', 'change@$c']);
    });

    test('a disabled control receives no click and does nothing', () {
      final doc = layoutHtml(
        '<form><fieldset disabled><input id="a" type="checkbox"></fieldset>'
        '<input id="b" type="checkbox" disabled>'
        '<button id="s" disabled>go</button></form>',
      );
      final host = _RecordingHost();
      final submitted = <int>[];
      final controller = controllerFor(doc, host: host)
        ..onFormSubmit = (form, submitter) => submitted.add(form);
      for (final id in ['a', 'b', 's']) {
        doc.arena.addEventListener(doc.byId(id), Atoms.click, 1);
        controller.clickNode(doc.byId(id));
      }
      expect(host.log, isEmpty);
      expect(submitted, isEmpty);
      expect(doc.arena.controls.isChecked(doc.byId('a')), isFalse);
      expect(doc.arena.controls.isChecked(doc.byId('b')), isFalse);
    });

    test('labels forward clicks to their control', () {
      final doc = layoutHtml(
        '<label id="l" for="c" style="display:block;height:20px">tick</label><input id="c" type="checkbox">',
      );
      final controller = InteractionController(doc);
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(doc.arena.controls.isChecked(doc.byId('c')), isTrue);
    });

    test('typing edits the focused field', () {
      final doc = layoutHtml(
        '<input id="i" type="text" style="display:block;margin:0">',
      );
      final host = _RecordingHost();
      final controller = controllerFor(doc, host: host);
      final rect = doc.rect('i');
      controller.pointerDown(rect[0] + 5, rect[1] + 5, 0);
      controller.pointerUp(rect[0] + 5, rect[1] + 5, 0);
      expect(controller.focused, doc.byId('i'));
      controller.keyDown('a', character: 'a');
      controller.keyDown('b', character: 'b');
      controller.keyDown('Backspace');
      expect(doc.arena.controls.value(doc.byId('i')), 'a');
      expect(doc.arena.attribute(doc.byId('i'), Atoms.valueAttr), isNull);
    });

    test('focus applies :focus styles', () {
      final doc = layoutHtml(
        '<input id="i" type="text" style="display:block;margin:0">',
        css: '#i:focus { color: red }',
      );
      final controller = InteractionController(doc);
      final rect = doc.rect('i');
      controller.pointerDown(rect[0] + 5, rect[1] + 5, 0);
      doc.pump(400, 600);
      expect(doc.styles.styleOf(doc.byId('i')).color, 0xFFFF0000);
    });

    test('focus-within reaches ancestors and focus-visible follows input', () {
      final doc = layoutHtml(
        '<div id="d"><input id="i" type="text" style="display:block;margin:0">'
        '<button id="b" style="display:block;height:20px">b</button></div>'
        '<p id="p">x</p>',
        css:
            '#d:focus-within { color: red } #p:focus-within { color: red } '
            ':focus-visible { background-color: blue }',
      );
      final controller = InteractionController(doc);
      final input = doc.rect('i');
      controller.pointerDown(input[0] + 5, input[1] + 5, 0);
      doc.pump(400, 600);
      final styles = doc.styles;
      expect(styles.styleOf(doc.byId('d')).color, 0xFFFF0000);
      expect(styles.styleOf(doc.byId('p')).color, isNot(0xFFFF0000));
      expect(styles.styleOf(doc.byId('i')).backgroundColor, 0xFF0000FF);
      final button = doc.rect('b');
      controller.pointerDown(button[0] + 5, button[1] + 5, 0);
      doc.pump(400, 600);
      expect(styles.styleOf(doc.byId('b')).backgroundColor, isNot(0xFF0000FF));
      expect(styles.styleOf(doc.byId('d')).color, 0xFFFF0000);
      controller.focusNode(DocumentArena.noNode);
      doc.pump(400, 600);
      expect(styles.styleOf(doc.byId('d')).color, isNot(0xFFFF0000));
      controller.keyDown('Tab');
      doc.pump(400, 600);
      expect(styles.styleOf(doc.byId('i')).backgroundColor, 0xFF0000FF);
    });

    test('script focus shows as the user last moved focus: not after a '
        'press, unless a key went down since or the element takes typing', () {
      final doc = layoutHtml(
        '<button id="a" style="display:block;height:20px">a</button>'
        '<button id="b" style="display:block;height:20px">b</button>'
        '<input id="i">',
        css: ':focus-visible { background-color: blue }',
      );
      final controller = InteractionController(doc);
      final styles = doc.styles;
      bool shown(String id) =>
          styles.styleOf(doc.byId(id)).backgroundColor == 0xFF0000FF;
      // Nothing moved focus yet: script focus shows.
      controller.focusNode(doc.byId('b'));
      doc.pump(400, 600);
      expect(shown('b'), isTrue);
      final a = doc.rect('a');
      controller.pointerDown(a[0] + 5, a[1] + 5, 0);
      doc.pump(400, 600);
      expect(shown('a'), isFalse);
      controller.focusNode(doc.byId('b'));
      doc.pump(400, 600);
      expect(shown('b'), isFalse);
      controller.focusNode(doc.byId('i'));
      doc.pump(400, 600);
      expect(shown('i'), isTrue);
      controller.dispatchKeyDown('Shift');
      controller.focusNode(doc.byId('a'));
      doc.pump(400, 600);
      expect(shown('a'), isTrue);
    });

    test('form submit events fire on the form', () {
      final doc = layoutHtml(
        '<form id="f"><button id="b" type="submit" style="display:block;height:20px">go</button></form>',
      );
      final host = _RecordingHost();
      final controller = controllerFor(doc, host: host);
      doc.arena.addEventListener(doc.byId('f'), Atoms.submit, 1);
      controller.pointerDown(5, 5, 0);
      controller.pointerUp(5, 5, 0);
      expect(
        host.log.any((e) => e.startsWith('submit@${doc.byId('f')}')),
        isTrue,
      );
    });
  });

  group('details', () {
    const html =
        '<details id="d"><summary id="s">title</summary><p id="p">body</p></details>';

    test('a closed details is as tall as its summary', () {
      final doc = layoutHtml(html);
      final summary = doc.layout.height(doc.byId('s'));
      expect(doc.layout.height(doc.byId('d')), summary);
    });

    test('clicking the summary opens and closes it', () {
      final doc = layoutHtml(html);
      final summary = doc.layout.height(doc.byId('s'));
      final controller = InteractionController(doc);
      controller.clickNode(doc.byId('s'));
      doc.pump(400, 600);
      expect(doc.layout.height(doc.byId('d')), greaterThan(summary));
      controller.clickNode(doc.byId('s'));
      doc.pump(400, 600);
      expect(doc.layout.height(doc.byId('d')), summary);
    });
  });
}
