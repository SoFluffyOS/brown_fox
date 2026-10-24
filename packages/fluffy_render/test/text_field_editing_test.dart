import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every event the page gets, and lets a test cancel some.
final class _Page implements ScriptHost {
  _Page(this.atoms);

  final AtomTable atoms;
  final List<DomEvent> events = [];
  final Set<String> cancels = {};

  List<String> get names => [
    for (final event in events) atoms.resolve(event.type),
  ];

  List<DomEvent> named(String name) => [
    for (final event in events)
      if (atoms.resolve(event.type) == name) event,
  ];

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
    if (event.currentTarget != event.target) return;
    events.add(event);
    if (cancels.contains(atoms.resolve(event.type))) {
      event.defaultPrevented = true;
    }
  }
}

const _field =
    'display:block;margin:0;padding:0;border:0;width:100px;height:20px;'
    'font-size:10px';

({FluffyDocument doc, InteractionController controller, _Page page, int node})
_setUp(String html, {String id = 'f'}) {
  final doc = layoutHtml(html);
  final page = _Page(doc.arena.atoms);
  doc.scripts = page;
  final node = doc.byId(id);
  for (var index = 0; index < doc.arena.length; index++) {
    doc.arena.stateFlags[index] |= StateFlags.hasListener;
  }
  return (
    doc: doc,
    controller: InteractionController(doc),
    page: page,
    node: node,
  );
}

void _click(
  InteractionController controller,
  double x,
  double y, {
  int count = 1,
  bool extend = false,
}) {
  controller.pointerDown(x, y, 0, clickCount: count, extend: extend);
  controller.pointerUp(x, y, 0, clickCount: count);
}

void main() {
  group('caret and selection', () {
    test('a click puts the caret where it lands and typing goes there', () {
      final (:doc, :controller, :page, :node) = _setUp(
        '<input id="f" value="hello" style="$_field">',
      );
      _click(controller, 21, 10);
      expect(controller.editor.selection, const TextControlSelection(2, 2));
      controller.editor.insert('X');
      expect(doc.arena.controls.value(node), 'heXllo');
      expect(controller.editor.selection.extent, 3);
    });

    test('shift moves select, and typing replaces the selection', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" value="hello world" style="$_field">',
      );
      _click(controller, 1, 10);
      controller.editor.move(TextUnit.word, forward: true, extend: true);
      expect(controller.editor.selectedText, 'hello');
      controller.editor.insert('bye');
      expect(doc.arena.controls.value(node), 'bye world');
      controller.editor.move(TextUnit.document, forward: true, extend: true);
      controller.editor.delete(TextUnit.character, forward: false);
      expect(doc.arena.controls.value(node), 'bye');
    });

    test('words are passed the way each platform passes them', () {
      final (doc: _, :controller, page: _, node: _) = _setUp(
        '<input id="f" value="one two, three" style="$_field">',
      );
      _click(controller, 1, 10);
      final editor = controller.editor;
      editor.move(TextUnit.word, forward: true);
      expect(editor.selection.extent, 3);
      editor.move(TextUnit.word, forward: true);
      expect(editor.selection.extent, 7);
      editor.placeCaret(0);
      editor.move(TextUnit.windowsWord, forward: true);
      expect(editor.selection.extent, 4);
      editor.move(TextUnit.document, forward: true);
      editor.move(TextUnit.word, forward: false);
      expect(editor.selection.extent, 9);
      editor.delete(TextUnit.word, forward: false);
      expect(editor.value, 'one three');
    });

    test('a double click selects a word and a triple click the line', () {
      final (doc: _, :controller, page: _, node: _) = _setUp(
        '<input id="f" value="alpha beta" style="$_field">',
      );
      _click(controller, 71, 10);
      _click(controller, 71, 10, count: 2);
      expect(controller.editor.selectedText, 'beta');
      _click(controller, 71, 10, count: 3);
      expect(controller.editor.selectedText, 'alpha beta');
    });

    test('dragging selects', () {
      final (doc: _, :controller, page: _, node: _) = _setUp(
        '<input id="f" value="alpha beta" style="$_field">',
      );
      controller.pointerDown(11, 10, 0);
      controller.pointerMove(41, 10, 0);
      controller.pointerUp(41, 10, 0);
      expect(controller.editor.selectedText, 'lph');
      expect(controller.editor.selection.backward, isFalse);
    });

    test('a shift click grows the selection', () {
      final (doc: _, :controller, page: _, node: _) = _setUp(
        '<input id="f" value="alpha beta" style="$_field">',
      );
      _click(controller, 21, 10);
      _click(controller, 61, 10, extend: true);
      expect(controller.editor.selectedText, 'pha ');
    });

    test('Tab into a field selects its value', () {
      final (doc: _, :controller, page: _, node: _) = _setUp(
        '<input id="f" value="abc" style="$_field">',
      );
      controller.keyDown('Tab');
      expect(controller.editor.selectedText, 'abc');
    });

    test('a long value scrolls so the caret shows', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" value="${'x' * 30}" style="$_field">',
      );
      _click(controller, 5, 10);
      controller.editor.move(TextUnit.document, forward: true);
      final scroll = FieldGeometry.of(doc.layout).scrollOf(node);
      expect(scroll.dx, greaterThan(190));
      controller.focusNode(DocumentArena.noNode);
      expect(FieldGeometry.of(doc.layout).scrollOf(node).dx, 0);
    });
  });

  group('changes and their events', () {
    test('typing fires beforeinput and input with the type and data', () {
      final (doc: _, :controller, :page, node: _) = _setUp(
        '<input id="f" style="$_field">',
      );
      _click(controller, 5, 10);
      page.events.clear();
      controller.editor.insert('a');
      controller.editor.delete(TextUnit.character, forward: false);
      expect(page.names, ['beforeinput', 'input', 'beforeinput', 'input']);
      final inputs = page.named('input');
      expect(
        [for (final e in inputs) e.inputType],
        [
          'insertText',
          'deleteContentBackward',
        ],
      );
      expect(inputs.first.data, 'a');
      expect(inputs.first.cancelable, isFalse);
    });

    test('a cancelled beforeinput changes nothing', () {
      final (:doc, :controller, :page, :node) = _setUp(
        '<input id="f" value="keep" style="$_field">',
      );
      _click(controller, 5, 10);
      page.cancels.add('beforeinput');
      controller.editor.insert('x');
      expect(doc.arena.controls.value(node), 'keep');
      expect(page.named('input'), isEmpty);
    });

    test('a cancelled keydown types nothing', () {
      final (:doc, :controller, :page, :node) = _setUp(
        '<input id="f" style="$_field">',
      );
      _click(controller, 5, 10);
      page.cancels.add('keydown');
      controller.keyDown('a', character: 'a');
      expect(doc.arena.controls.value(node), '');
      expect(page.names, contains('keyup'));
    });

    test('change fires on leaving a changed field, before blur', () {
      final (doc: _, :controller, :page, node: _) = _setUp(
        '<input id="f" style="$_field"><button id="b">b</button>',
      );
      _click(controller, 5, 10);
      controller.editor.insert('a');
      page.events.clear();
      controller.focusNode(DocumentArena.noNode);
      expect(page.names.take(2), ['change', 'blur']);
      _click(controller, 5, 10);
      page.events.clear();
      controller.focusNode(DocumentArena.noNode);
      expect(page.names, isNot(contains('change')));
    });

    test('Enter commits and submits through the form button', () {
      final (:doc, :controller, :page, node: _) = _setUp(
        '<form id="form"><input id="f" style="$_field">'
        '<button id="go">go</button></form>',
      );
      final submitted = <(int, int)>[];
      controller.onFormSubmit = (form, submitter) =>
          submitted.add((form, submitter));
      _click(controller, 5, 10);
      controller.editor.insert('q');
      page.events.clear();
      controller.keyDown('Enter');
      expect(page.names, containsAllInOrder(['keydown', 'change', 'click']));
      expect(submitted, [(doc.byId('form'), doc.byId('go'))]);
    });

    test('maxlength keeps typing and pasting short', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" maxlength="5" value="abc" style="$_field">',
      );
      _click(controller, 95, 10);
      controller.editor.paste('defgh');
      expect(doc.arena.controls.value(node), 'abcde');
      controller.editor.insert('z');
      expect(doc.arena.controls.value(node), 'abcde');
    });

    test('undo takes back a run of typing, redo makes it again', () {
      final (:doc, :controller, :page, :node) = _setUp(
        '<input id="f" style="$_field">',
      );
      _click(controller, 5, 10);
      for (final letter in ['a', 'b', 'c']) {
        controller.editor.insert(letter);
      }
      controller.editor.move(TextUnit.character, forward: false);
      controller.editor.insert('X');
      expect(doc.arena.controls.value(node), 'abXc');
      page.events.clear();
      expect(controller.editor.undo(), isTrue);
      expect(doc.arena.controls.value(node), 'abc');
      expect(page.named('input').single.inputType, 'historyUndo');
      controller.editor.undo();
      expect(doc.arena.controls.value(node), '');
      controller.editor.redo();
      expect(doc.arena.controls.value(node), 'abc');
    });

    test('a password gives nothing away and is one word', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" type="password" value="se cret" style="$_field">',
      );
      _click(controller, 5, 10);
      controller.editor.selectAll();
      expect(controller.editor.selectedText, '');
      expect(controller.editor.cut(), isNull);
      controller.editor.placeCaret(7);
      controller.editor.move(TextUnit.word, forward: false);
      expect(controller.editor.selection.extent, 0);
      expect(FieldGeometry.of(doc.layout).shownText(node), '•••••••');
    });

    test('a number field takes numbers and steps with the arrows', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" type="number" step="5" style="$_field">',
      );
      _click(controller, 5, 10);
      controller.editor.insert('1a2');
      expect(doc.arena.controls.value(node), '12');
      controller.editor.step(up: true);
      expect(doc.arena.controls.value(node), '17');
    });

    test('a readonly field selects but does not change', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" readonly value="fixed" style="$_field">',
      );
      _click(controller, 5, 10);
      controller.editor.selectAll();
      expect(controller.editor.selectedText, 'fixed');
      controller.editor.insert('x');
      controller.editor.delete(TextUnit.character, forward: false);
      expect(doc.arena.controls.value(node), 'fixed');
    });
  });

  group('autofocus', () {
    test('the first autofocus field takes focus once', () {
      final (:doc, :controller, page: _, node: _) = _setUp(
        '<input id="a" style="$_field"><input id="f" autofocus style="$_field">'
        '<input id="g" autofocus style="$_field">',
      );
      expect(controller.autofocus(), isTrue);
      expect(controller.focused, doc.byId('f'));
      expect(controller.editor.node, doc.byId('f'));
      controller.focusNode(doc.byId('a'));
      expect(controller.autofocus(), isFalse);
      expect(controller.focused, doc.byId('a'));
    });

    test('a page whose user already focused something keeps it', () {
      final (:doc, :controller, page: _, node: _) = _setUp(
        '<input id="a" style="$_field"><input id="f" autofocus style="$_field">',
      );
      controller.focusNode(doc.byId('a'));
      expect(controller.autofocus(), isFalse);
      expect(controller.focused, doc.byId('a'));
    });
  });

  group('textarea', () {
    test('Enter breaks the line and the arrows move between lines', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<textarea id="f" style="$_field;height:60px"></textarea>',
      );
      _click(controller, 5, 5);
      controller.editor.insert('abcd');
      controller.keyDown('Enter');
      controller.editor.insert('ef');
      expect(doc.arena.controls.value(node), 'abcd\nef');
      controller.editor.moveVertically(down: false);
      expect(controller.editor.selection.extent, 2);
      controller.editor.move(TextUnit.line, forward: true);
      expect(controller.editor.selection.extent, 4);
      controller.editor.moveVertically(down: true);
      expect(controller.editor.selection.extent, 7);
    });
  });

  group('input methods', () {
    test('composition fires its events and commits the composed text', () {
      final (:doc, :controller, :page, :node) = _setUp(
        '<input id="f" style="$_field">',
      );
      _click(controller, 5, 10);
      page.events.clear();
      final editor = controller.editor;
      editor.applyPlatformValue(
        const EditingValue('n', 1, 1, composingStart: 0, composingEnd: 1),
      );
      expect(editor.isComposing, isTrue);
      editor.applyPlatformValue(
        const EditingValue('に', 1, 1, composingStart: 0, composingEnd: 1),
      );
      editor.applyPlatformValue(const EditingValue('日', 1, 1));
      expect(doc.arena.controls.value(node), '日');
      expect(editor.isComposing, isFalse);
      expect(page.names, [
        'compositionstart',
        'beforeinput',
        'compositionupdate',
        'input',
        'beforeinput',
        'compositionupdate',
        'input',
        'beforeinput',
        'compositionupdate',
        'input',
        'compositionend',
      ]);
      expect(page.named('compositionend').single.data, '日');
      expect(page.named('input').first.isComposing, isTrue);
    });

    test('a dead key accent replaces the mark it showed', () {
      final (:doc, :controller, page: _, :node) = _setUp(
        '<input id="f" value="caf" style="$_field">',
      );
      _click(controller, 95, 10);
      final editor = controller.editor;
      editor.applyPlatformValue(
        const EditingValue('caf´', 4, 4, composingStart: 3, composingEnd: 4),
      );
      editor.applyPlatformValue(const EditingValue('café', 4, 4));
      expect(doc.arena.controls.value(node), 'café');
      expect(editor.selection.extent, 4);
    });

    test('plain typing from the platform is insertText', () {
      final (doc: _, :controller, :page, node: _) = _setUp(
        '<input id="f" value="ab" style="$_field">',
      );
      _click(controller, 95, 10);
      page.events.clear();
      controller.editor.applyPlatformValue(const EditingValue('ab😀', 4, 4));
      final input = page.named('input').single;
      expect(input.inputType, 'insertText');
      expect(input.data, '😀');
      controller.editor.delete(TextUnit.character, forward: false);
      expect(controller.editor.value, 'ab');
    });
  });
}
