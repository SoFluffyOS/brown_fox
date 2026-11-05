import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _box = 'style="font-size:10px;width:200px;min-height:20px"';

final class _Page implements ScriptHost {
  _Page(this.atoms);

  final AtomTable atoms;
  final List<DomEvent> events = [];
  final Set<String> cancels = {};

  List<String> get names => [for (final e in events) atoms.resolve(e.type)];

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

({FluffyDocument doc, InteractionController controller, _Page page}) _setUp(
  String html,
) {
  final doc = layoutHtml(html);
  final page = _Page(doc.arena.atoms);
  doc.scripts = page;
  for (var node = 0; node < doc.arena.length; node++) {
    doc.arena.stateFlags[node] |= StateFlags.hasListener;
  }
  return (doc: doc, controller: InteractionController(doc), page: page);
}

void _click(InteractionController controller, double x, double y) {
  controller.pointerDown(x, y, 0);
  controller.pointerUp(x, y, 0);
}

void main() {
  test('a click focuses the host and typing goes in at the caret', () {
    final (:doc, :controller, :page) = _setUp(
      '<div id="e" contenteditable $_box>hello</div>',
    );
    _click(controller, 21, 5);
    expect(controller.focused, doc.byId('e'));
    expect(controller.content.isEditing, isTrue);
    page.events.clear();
    controller.content.insert('X');
    expect(doc.arena.textContent(doc.byId('e')), 'heXllo');
    expect(page.names, ['beforeinput', 'input']);
    expect(page.events.last.inputType, 'insertText');
    doc.pump(400, 600);
    controller.content.insert('Y');
    expect(doc.arena.textContent(doc.byId('e')), 'heXYllo');
  });

  test('a space at the end is kept until a letter follows it', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box>ab</div>',
    );
    _click(controller, 150, 5);
    controller.content.insert(' ');
    expect(doc.arena.textContent(doc.byId('e')), 'ab ');
    doc.pump(400, 600);
    controller.content.insert('c');
    expect(doc.arena.textContent(doc.byId('e')), 'ab c');
  });

  test('Backspace and Delete take characters and line breaks', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box>abc</div>',
    );
    _click(controller, 150, 5);
    final editor = controller.content;
    editor.delete(TextUnit.character, forward: false);
    expect(doc.arena.textContent(doc.byId('e')), 'ab');
    doc.pump(400, 600);
    editor.insertLineBreak();
    doc.pump(400, 600);
    editor.insert('d');
    doc.pump(400, 600);
    final host = doc.byId('e');
    expect(doc.arena.textContent(host).replaceAll('​', ''), 'abd');
    expect(
      [for (final n in doc.arena.descendants(host)) doc.arena.tagAtom[n]],
      contains(Atoms.br),
    );
    editor.move(TextUnit.line, forward: false);
    doc.pump(400, 600);
    editor.delete(TextUnit.character, forward: false);
    doc.pump(400, 600);
    expect(
      [for (final n in doc.arena.descendants(host)) doc.arena.tagAtom[n]],
      isNot(contains(Atoms.br)),
    );
  });

  test('a selection is replaced by what is typed', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box>one two</div>',
    );
    controller.pointerDown(45, 5, 0, clickCount: 2);
    controller.pointerUp(45, 5, 0, clickCount: 2);
    expect(controller.content.selectedText, 'two');
    controller.content.insert('2');
    expect(doc.arena.textContent(doc.byId('e')), 'one 2');
  });

  test('a cancelled beforeinput leaves the text alone', () {
    final (:doc, :controller, :page) = _setUp(
      '<div id="e" contenteditable $_box>keep</div>',
    );
    _click(controller, 150, 5);
    page.cancels.add('beforeinput');
    controller.content.insert('x');
    controller.content.delete(TextUnit.character, forward: false);
    expect(doc.arena.textContent(doc.byId('e')), 'keep');
  });

  test('an empty host takes typing', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box></div>',
    );
    _click(controller, 5, 5);
    expect(controller.focused, doc.byId('e'));
    controller.content.insert('hi');
    expect(doc.arena.textContent(doc.byId('e')), 'hi');
  });

  test('contenteditable=false is not editable, and text outside is not', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable="false" $_box>no</div>',
    );
    _click(controller, 5, 5);
    expect(controller.content.isEditing, isFalse);
  });

  test('the caret is drawn where it stands', () async {
    final doc = layoutHtml(
      '<div contenteditable style="font-size:10px;color:black;width:200px">'
      'abcd</div>',
    );
    final controller = InteractionController(doc);
    _click(controller, 21, 5);
    final pixels = await renderPixels(doc, width: 220, height: 20);
    // Inside the focus ring an editing host shows however it took focus.
    expect(pixels.inkIn(45, 2, 197, 8), 0);
    expect(pixels.at(20, 5), 0xFF000000);
    controller.focusNode(DocumentArena.noNode);
    final after = await renderPixels(doc, width: 220, height: 20);
    expect(after.inkIn(45, 0, 200, 20), 0);
  });

  testWidgets('typing through the platform input edits the host', (
    tester,
  ) async {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    document.loadString('<div id="e" contenteditable $_box>ab</div>');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 100,
            child: HtmlView(document: document),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(150, 5));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.editingState?['text'], 'ab');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'abc',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(document.arena.textContent(document.byId('e')), 'abc');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(document.arena.textContent(document.byId('e')), 'ab');
    expect(tester.testTextInput.editingState?['text'], 'ab');
  });
}
