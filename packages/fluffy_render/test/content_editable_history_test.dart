import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _box = 'style="font-size:10px;width:200px;min-height:20px"';

final class _Page implements ScriptHost {
  _Page(this.atoms);

  final AtomTable atoms;
  final List<DomEvent> events = [];
  final Set<String> cancels = {};

  List<String> get inputs => [
    for (final event in events)
      '${atoms.resolve(event.type)}:${event.inputType}',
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
    final name = atoms.resolve(event.type);
    if (name != 'beforeinput' && name != 'input') return;
    events.add(event);
    if (cancels.contains('$name:${event.inputType}')) {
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
  final controller = InteractionController(doc);
  controller.pointerDown(150, 5, 0);
  controller.pointerUp(150, 5, 0);
  return (doc: doc, controller: controller, page: page);
}

void main() {
  test('undo takes back a typing run and a line break, redo makes them', () {
    final (:doc, :controller, :page) = _setUp(
      '<div id="e" contenteditable $_box>ab</div>',
    );
    final editor = controller.content;
    String text() =>
        doc.arena.textContent(doc.byId('e')).replaceAll('\u200B', '');
    editor
      ..insert('c')
      ..insert('d');
    editor.insertLineBreak();
    editor.insert('e');
    expect(text(), 'abcde');
    page.events.clear();
    expect(editor.undo(), isTrue);
    expect(text(), 'abcd');
    expect(page.inputs, ['beforeinput:historyUndo', 'input:historyUndo']);
    expect(editor.undo(), isTrue);
    expect(text(), 'abcd');
    expect(
      doc.arena
          .descendants(doc.byId('e'))
          .any(
            (node) => doc.arena.tagAtom[node] == Atoms.br,
          ),
      isFalse,
    );
    expect(editor.undo(), isTrue);
    expect(text(), 'ab');
    expect(editor.undo(), isFalse);
    page.events.clear();
    expect(editor.redo(), isTrue);
    expect(text(), 'abcd');
    expect(page.inputs, ['beforeinput:historyRedo', 'input:historyRedo']);
    editor.insert('x');
    expect(text(), 'abcdx');
    expect(editor.redo(), isFalse);
  });

  test('undo puts the caret back where the edit started', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box>ab</div>',
    );
    final editor = controller.content;
    editor.insert('cd');
    editor.undo();
    editor.insert('z');
    expect(doc.arena.textContent(doc.byId('e')), 'abz');
  });

  test('a cancelled historyUndo leaves the text alone', () {
    final (:doc, :controller, :page) = _setUp(
      '<div id="e" contenteditable $_box>ab</div>',
    );
    controller.content.insert('c');
    page.cancels.add('beforeinput:historyUndo');
    page.events.clear();
    expect(controller.content.undo(), isTrue);
    expect(doc.arena.textContent(doc.byId('e')), 'abc');
    expect(page.inputs, ['beforeinput:historyUndo']);
  });

  test('the history keeps only its newest steps', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box>ab</div>',
    );
    final editor = controller.content;
    const edits = ContentHistory.limit + 20;
    for (var index = 0; index < edits; index++) {
      editor.insertLineBreak();
    }
    var undone = 0;
    while (editor.undo()) {
      undone++;
      if (undone > edits) break;
    }
    expect(undone, ContentHistory.limit);
    final breaks = doc.arena
        .descendants(doc.byId('e'))
        .where((node) => doc.arena.tagAtom[node] == Atoms.br);
    expect(breaks.length, 20);
  });

  test('a script changing the text drops the history', () {
    final (:doc, :controller, page: _) = _setUp(
      '<div id="e" contenteditable $_box>ab</div>',
    );
    controller.content.insert('c');
    final text = doc.arena.firstChildIdx[doc.byId('e')];
    doc.arena.setText(text, 'script');
    expect(controller.content.undo(), isFalse);
    expect(doc.arena.textContent(doc.byId('e')), 'script');
  });

  testWidgets(
    'the platform undo and redo keys reach the editing host',
    (tester) async {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString('<div id="e" contenteditable $_box>ab</div>');
      late InteractionController interaction;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 100,
              child: HtmlView(
                document: document,
                onInteraction: (controller) => interaction = controller,
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(150, 5));
      await tester.pump();
      interaction.content.insert('c');
      String text() => document.arena.textContent(document.byId('e'));
      final isMac = defaultTargetPlatform == TargetPlatform.macOS;
      final command = switch (isMac) {
        true => LogicalKeyboardKey.metaLeft,
        false => LogicalKeyboardKey.controlLeft,
      };
      Future<void> chord(LogicalKeyboardKey key, {bool shift = false}) async {
        await tester.sendKeyDownEvent(command);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(command);
        await tester.pump();
      }

      await chord(LogicalKeyboardKey.keyZ);
      expect(text(), 'ab');
      await chord(LogicalKeyboardKey.keyZ, shift: true);
      expect(text(), 'abc');
      if (isMac) return;
      await chord(LogicalKeyboardKey.keyZ);
      expect(text(), 'ab');
      await chord(LogicalKeyboardKey.keyY);
      expect(text(), 'abc');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );
}
