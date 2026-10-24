import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _field =
    'display:block;margin:0;padding:0;border:0;width:150px;height:20px;'
    'font-size:10px';

FluffyDocument _document(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

/// Records the page's events by name, with what an input event inserted.
final class _Page implements ScriptHost {
  _Page(this.atoms);

  final AtomTable atoms;
  final List<String> log = [];
  final List<DomEvent> keys = [];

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
    if (name == 'keydown') keys.add(event);
    log.add(switch (name) {
      'input' => 'input:${event.inputType}:${event.data}',
      _ => name,
    });
  }
}

Future<({FluffyDocument document, InteractionController interaction})> _show(
  WidgetTester tester,
  String html,
) async {
  final document = _document(html);
  late InteractionController interaction;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 200,
          child: HtmlView(
            document: document,
            onInteraction: (controller) => interaction = controller,
          ),
        ),
      ),
    ),
  );
  return (document: document, interaction: interaction);
}

_Page _listen(FluffyDocument document) {
  final page = _Page(document.arena.atoms);
  document.scripts = page;
  for (var node = 0; node < document.arena.length; node++) {
    document.arena.stateFlags[node] |= StateFlags.hasListener;
  }
  return page;
}

int _field0(FluffyDocument document) => document.byId('f');

void main() {
  testWidgets('a click on a field connects it to the platform text input', (
    tester,
  ) async {
    final (:document, interaction: _) = await _show(
      tester,
      '<input id="f" value="ab" style="$_field">',
    );
    expect(tester.testTextInput.hasAnyClients, isFalse);
    await tester.tapAt(const Offset(15, 10));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    final state = tester.testTextInput.editingState;
    expect(state?['text'], 'ab');
    expect(state?['selectionBase'], 2);
    expect(document.arena.controls.selectionOf(_field0(document))?.end, 2);
  });

  testWidgets('what the input method types lands in the field', (
    tester,
  ) async {
    final (:document, interaction: _) = await _show(
      tester,
      '<input id="f" style="$_field">',
    );
    final page = _listen(document);
    await tester.tapAt(const Offset(5, 10));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'é',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      ),
    );
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'é',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    tester.testTextInput.enterText('é😀');
    await tester.pump();
    expect(document.arena.controls.value(_field0(document)), 'é😀');
    expect(
      page.log,
      containsAllInOrder(['compositionstart', 'compositionend']),
    );
    expect(page.log.last, 'input:insertText:😀');
  });

  testWidgets('an autofocus field is focused and ready for typing', (
    tester,
  ) async {
    final (:document, :interaction) = await _show(
      tester,
      '<input id="f" autofocus style="$_field">',
    );
    await tester.pump();
    expect(interaction.focused, _field0(document));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    tester.testTextInput.enterText('hi');
    await tester.pump();
    expect(document.arena.controls.value(_field0(document)), 'hi');
  });

  testWidgets('the caret blinks, comes back solid on typing, and hides '
      'while the keyboard is elsewhere', (tester) async {
    final (:document, interaction: _) = await _show(
      tester,
      '<input id="f" style="$_field">',
    );
    await tester.tapAt(const Offset(5, 10));
    await tester.pump();
    final geometry = FieldGeometry.of(document.layout);
    expect(geometry.caretShown, isTrue);
    await tester.pump(HtmlView.caretBlink);
    expect(geometry.caretShown, isFalse);
    tester.testTextInput.enterText('a');
    await tester.pump();
    expect(geometry.caretShown, isTrue);
    await tester.pump(HtmlView.caretBlink * 2);
    expect(geometry.caretShown, isTrue);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(geometry.caretShown, isFalse);
  });

  testWidgets('a value script sets reaches the platform', (tester) async {
    final (:document, interaction: _) = await _show(
      tester,
      '<input id="f" value="ab" style="$_field">',
    );
    await tester.tapAt(const Offset(15, 10));
    await tester.pump();
    document.arena.controls
      ..setValue(_field0(document), 'from script')
      ..setSelection(_field0(document), 11, 11);
    document.notifyChanged();
    await tester.pump();
    expect(tester.testTextInput.editingState?['text'], 'from script');
    expect(tester.testTextInput.editingState?['selectionBase'], 11);
  });

  testWidgets('a password field asks for secure input', (tester) async {
    await _show(tester, '<input id="f" type="password" style="$_field">');
    await tester.tapAt(const Offset(5, 10));
    await tester.pump();
    final setClient = tester.testTextInput.log.lastWhere(
      (call) => call.method == 'TextInput.setClient',
    );
    final configuration = (setClient.arguments as List)[1] as Map;
    expect(configuration['obscureText'], isTrue);
  });

  testWidgets('keys report their DOM key, code and modifiers', (tester) async {
    final (:document, interaction: _) = await _show(
      tester,
      '<input id="f" style="$_field">',
    );
    final page = _listen(document);
    await tester.tapAt(const Offset(5, 10));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final shift = page.keys.first;
    expect(shift.key, 'Shift');
    expect(shift.code, 'ShiftLeft');
    final arrow = page.keys[1];
    expect(arrow.key, 'ArrowLeft');
    expect(arrow.code, 'ArrowLeft');
    expect(arrow.shift, isTrue);
  });

  group('Linux and Windows keys', () {
    testWidgets(
      'arrows, Ctrl words, Home and End move; Backspace deletes',
      (tester) async {
        final (:document, :interaction) = await _show(
          tester,
          '<input id="f" value="one two" style="$_field">',
        );
        await tester.tapAt(const Offset(145, 10));
        await tester.pump();
        final editor = interaction.editor;
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        expect(editor.selection.extent, 0);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(editor.selection.extent, switch (defaultTargetPlatform) {
          TargetPlatform.windows => 4,
          _ => 3,
        });
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(editor.selectedText, switch (defaultTargetPlatform) {
          TargetPlatform.windows => 'two',
          _ => ' two',
        });
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        expect(
          document.arena.controls.value(_field0(document)),
          switch (defaultTargetPlatform) {
            TargetPlatform.windows => 'one ',
            _ => 'one',
          },
        );
        expect(tester.testTextInput.editingState?['text'], editor.value);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.windows,
      }),
    );

    testWidgets(
      'Ctrl+A, C, X, V and Z work on the field',
      (tester) async {
        final clipboard = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard.add((call.arguments as Map)['text'] as String);
            }
            if (call.method == 'Clipboard.getData') {
              return {'text': 'pasted'};
            }
            return null;
          },
        );
        final (:document, :interaction) = await _show(
          tester,
          '<input id="f" value="copy me" style="$_field">',
        );
        await tester.tapAt(const Offset(5, 10));
        await tester.pump();
        Future<void> chord(LogicalKeyboardKey key) async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(key);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
        }

        await chord(LogicalKeyboardKey.keyA);
        expect(interaction.editor.selectedText, 'copy me');
        await chord(LogicalKeyboardKey.keyC);
        expect(clipboard, ['copy me']);
        await chord(LogicalKeyboardKey.keyX);
        expect(clipboard, ['copy me', 'copy me']);
        expect(interaction.editor.value, '');
        await chord(LogicalKeyboardKey.keyV);
        expect(interaction.editor.value, 'pasted');
        await chord(LogicalKeyboardKey.keyZ);
        expect(interaction.editor.value, '');
        expect(document.arena.controls.value(_field0(document)), '');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'Enter submits and Tab moves on, as in any browser',
      (tester) async {
        final (:document, :interaction) = await _show(
          tester,
          '<form id="form"><input id="f" style="$_field">'
          '<input id="g" style="$_field"></form>',
        );
        final submitted = <int>[];
        interaction.onFormSubmit = (form, _) => submitted.add(form);
        await tester.tapAt(const Offset(5, 10));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        expect(interaction.focused, document.byId('g'));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(submitted, [document.byId('form')]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  });

  group('macOS keys', () {
    testWidgets(
      'Option and Cmd arrows move through the system key bindings',
      (tester) async {
        final (document: _, :interaction) = await _show(
          tester,
          '<input id="f" value="one two" style="$_field">',
        );
        await tester.tapAt(const Offset(145, 10));
        await tester.pump();
        final editor = interaction.editor;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(editor.selection.extent, 4);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(editor.selectedText, 'one ');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(editor.value, 'two');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(editor.selection.extent, 1);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'Cmd+A selects the field and Cmd+Z undoes',
      (tester) async {
        final (document: _, :interaction) = await _show(
          tester,
          '<input id="f" value="hello" style="$_field">',
        );
        await tester.tapAt(const Offset(5, 10));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        expect(interaction.editor.selectedText, 'hello');
        tester.testTextInput.enterText('x');
        await tester.pump();
        expect(interaction.editor.value, 'x');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        expect(interaction.editor.value, 'hello');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'Cmd shortcuts the field does not use go on to the host',
      (tester) async {
        final document = _document('<input id="f" style="$_field">');
        final seen = <String>[];
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.keyL, meta: true):
                    VoidCallbackIntent(_noop),
              },
              child: Actions(
                actions: {
                  VoidCallbackIntent: CallbackAction<VoidCallbackIntent>(
                    onInvoke: (_) => seen.add('address'),
                  ),
                },
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: HtmlView(document: document),
                ),
              ),
            ),
          ),
        );
        await tester.tapAt(const Offset(5, 10));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        expect(seen, ['address']);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });

  testWidgets('a double click selects a word, a drag selects a range', (
    tester,
  ) async {
    final (document: _, :interaction) = await _show(
      tester,
      '<input id="f" value="alpha beta" style="$_field">',
    );
    await tester.tapAt(const Offset(75, 10));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(75, 10));
    await tester.pump();
    expect(interaction.editor.selectedText, 'beta');
    // A press a second later starts a new series of clicks.
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.down(
      const Offset(11, 10),
      timeStamp: const Duration(seconds: 1),
    );
    await gesture.moveTo(const Offset(41, 10));
    await gesture.up();
    await tester.pump();
    expect(interaction.editor.selectedText, 'lph');
  });
}

void _noop() {}
