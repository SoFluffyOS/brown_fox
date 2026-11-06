import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style =
    'p, h1, h2, ul, ol, blockquote { margin: 0 0 10px } '
    'body { margin: 0 }';

/// A host that keeps the Markdown and makes each change the view reports.
class _Host extends StatefulWidget {
  const _Host(
    this.markdown, {
    this.controller,
    this.onLink,
    this.slotBuilder,
    this.format = const MarkdownFormat(),
    this.commandOf,
    this.enterSlot,
    this.clipboard,
  });

  final String markdown;
  final HtmlDocumentController? controller;
  final void Function(String href)? onLink;
  final HtmlSlotBuilder? slotBuilder;
  final MarkdownFormat format;
  final EditCommand? Function(KeyEvent event)? commandOf;
  final bool Function(int node, {required bool down})? enterSlot;
  final PageClipboard? clipboard;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String markdown = widget.markdown;
  final changes = <SourceChange>[];
  SourceSelection? selection;
  late final DocumentEditing editing = DocumentEditing(
    onChange: _changed,
    onSelectionChanged: (value) => selection = value,
    blinks: false,
    commandOf: widget.commandOf,
    enterSlot: widget.enterSlot,
    clipboard: widget.clipboard,
  );

  void _changed(SourceChange change) {
    changes.add(change);
    setState(() => markdown = change.applyTo(markdown));
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 10,
          height: 2,
          color: Color(0xFF000000),
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: HtmlDocumentView(
                html: markdown,
                format: widget.format,
                styleSheet: _style,
                controller: widget.controller,
                editing: editing,
                onLinkTap: widget.onLink,
                slotBuilder: widget.slotBuilder,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A clipboard that keeps what it is given.
class _RecordingClipboard implements PageClipboard {
  _RecordingClipboard({this.acceptsHtml = true});

  @override
  final bool acceptsHtml;
  final writes = <(String, String?)>[];

  @override
  Future<void> write(String text, {String? html}) async =>
      writes.add((text, html));
}

/// A host that makes each change the view reports a while later, in order,
/// as one that sends it through a queue or another isolate does.
class _LateHost extends StatefulWidget {
  const _LateHost(this.markdown, {required this.controller});

  final String markdown;
  final HtmlDocumentController controller;

  @override
  State<_LateHost> createState() => _LateHostState();
}

class _LateHostState extends State<_LateHost> {
  late String markdown = widget.markdown;
  final pending = <SourceChange>[];
  late final DocumentEditing editing = DocumentEditing(
    onChange: pending.add,
    blinks: false,
  );

  /// Makes the oldest change not made yet.
  void applyOne() {
    if (pending.isEmpty) return;
    final change = pending.removeAt(0);
    setState(() => markdown = change.applyTo(markdown));
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 10,
          height: 2,
          color: Color(0xFF000000),
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlDocumentView(
              html: markdown,
              format: const MarkdownFormat(),
              styleSheet: _style,
              controller: widget.controller,
              editing: editing,
            ),
          ),
        ),
      ),
    ),
  );
}

_HostState _state(WidgetTester tester) =>
    tester.state<_HostState>(find.byType(_Host));

String _markdown(WidgetTester tester) => _state(tester).markdown;

Offset _origin(WidgetTester tester) =>
    tester.getTopLeft(find.byType(HtmlDocumentView));

/// Taps the first line at character [column]: the test font draws each
/// character 10 pixels wide, the line 20 pixels tall.
Future<void> _tapAt(WidgetTester tester, int column, {int line = 0}) async {
  await tester.tapAt(
    _origin(tester) + Offset(column * 10.0 + 1, line * 30.0 + 10),
  );
  await tester.pump();
}

/// What the platform's text input holds: the last value the view sent,
/// or the last one typed since.
TextEditingValue _platform = TextEditingValue.empty;
Map<String, dynamic>? _lastSent;

TextEditingValue _platformValue(WidgetTester tester) {
  final sent = tester.testTextInput.editingState;
  if (sent != null && !identical(sent, _lastSent)) {
    _lastSent = sent;
    _platform = TextEditingValue(
      text: sent['text'] as String? ?? '',
      selection: TextSelection(
        baseOffset: (sent['selectionBase'] as int? ?? 0).clamp(0, 1 << 20),
        extentOffset: (sent['selectionExtent'] as int? ?? 0).clamp(0, 1 << 20),
      ),
    );
  }
  return _platform;
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    final current = _platformValue(tester);
    final next = current.text.replaceRange(
      current.selection.start,
      current.selection.end,
      character,
    );
    _platform = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: current.selection.start + character.length,
      ),
    );
    tester.testTextInput.updateEditingValue(_platform);
    await tester.pump();
  }
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  testWidgets('a tap places the caret, typing goes into the Markdown', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('Hello world'));
    await _tapAt(tester, 5);
    expect(_state(tester).selection, (base: 5, extent: 5));
    await _type(tester, ',');
    expect(_markdown(tester), 'Hello, world');
    await _type(tester, ' big');
    expect(_markdown(tester), 'Hello, big world');
  });

  testWidgets('text typed at the end of emphasis goes inside it', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('a *word* b'));
    await _tapAt(tester, 6);
    await _type(tester, 's');
    expect(_markdown(tester), 'a *words* b');
  });

  testWidgets('Backspace deletes a character, and joins at a block start', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('abc\n\ndef'));
    await _tapAt(tester, 2);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_markdown(tester), 'ac\n\ndef');
    await _tapAt(tester, 0, line: 1);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_markdown(tester), 'acdef');
    await _type(tester, 'X');
    expect(_markdown(tester), 'acXdef');
  });

  testWidgets('Enter splits a paragraph and goes on in a list', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('- one'));
    final origin = _origin(tester);
    // The item's text starts after the list's indent.
    final geometry = _geometry(tester);
    final end = geometry.caretRect(5);
    expect(end, isNotNull);
    await tester.tapAt(
      origin + (end?.center ?? Offset.zero) + const Offset(5, 0),
    );
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_markdown(tester), '- one\n- ');
    await _type(tester, 'two');
    expect(_markdown(tester), '- one\n- two');
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_markdown(tester), '- one\n- two\n\n');
    await _type(tester, 'after');
    expect(_markdown(tester), '- one\n- two\n\nafter');
  });

  testWidgets('arrows move the caret, Shift selects, typing replaces', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('abcdef'));
    await _tapAt(tester, 1);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(_state(tester).selection, (base: 2, extent: 2));
    await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(_state(tester).selection, (base: 2, extent: 4));
    await _type(tester, 'X');
    expect(_markdown(tester), 'abXef');
    await _key(tester, LogicalKeyboardKey.home);
    expect(_state(tester).selection, (base: 0, extent: 0));
    await _key(tester, LogicalKeyboardKey.end);
    expect(_state(tester).selection, (base: 5, extent: 5));
  });

  testWidgets('arrows step over marks: one press per character shown', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('a **b** c'));
    await _tapAt(tester, 0);
    final steps = <int>[];
    for (var press = 0; press < 5; press++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
      steps.add(_state(tester).selection?.extent ?? -1);
    }
    expect(steps, [1, 2, 5, 8, 9]);
  });

  testWidgets('Up and Down keep to the column across lines', (tester) async {
    await tester.pumpWidget(const _Host('abcdef\n\nghijkl'));
    await _tapAt(tester, 3);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(_state(tester).selection, (base: 11, extent: 11));
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(_state(tester).selection, (base: 3, extent: 3));
  });

  testWidgets('an input method composes, then commits', (tester) async {
    await tester.pumpWidget(const _Host('xin'));
    await _tapAt(tester, 3);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'xin ch',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange(start: 4, end: 6),
      ),
    );
    await tester.pump();
    expect(_markdown(tester), 'xin ch');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'xin chà',
        selection: TextSelection.collapsed(offset: 7),
        composing: TextRange(start: 4, end: 7),
      ),
    );
    await tester.pump();
    expect(_markdown(tester), 'xin chà');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'xin chào',
        selection: TextSelection.collapsed(offset: 8),
      ),
    );
    await tester.pump();
    expect(_markdown(tester), 'xin chào');
    expect(_state(tester).selection, (base: 8, extent: 8));
  });

  testWidgets('the controller reads and moves the selection, and edits', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_Host('one two', controller: controller));
    await _tapAt(tester, 2);
    expect(controller.editSelection, (base: 2, extent: 2));
    controller.selectSource((base: 4, extent: 7));
    await tester.pump();
    expect(controller.editSelection, (base: 4, extent: 7));
    expect(controller.editSource(const ReplaceText(4, 7, 'three')), isTrue);
    await tester.pump();
    expect(_markdown(tester), 'one three');
    expect(controller.editSelection, (base: 9, extent: 9));
  });

  testWidgets('a link opens only with Control held while editing', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(_Host('[link](u)', onLink: opened.add));
    await _tapAt(tester, 1);
    expect(opened, isEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _tapAt(tester, 1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(opened, ['u']);
  });

  testWidgets('a caret on a line of its own shows there', (tester) async {
    await tester.pumpWidget(const _Host('abc'));
    await _tapAt(tester, 3);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_markdown(tester), 'abc\n\n');
    final caret = _geometry(tester).caretRect(5);
    expect(caret, isNotNull);
    expect(caret?.top, greaterThan(19));
  });

  testWidgets('a host that makes the changes later keeps the caret', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_LateHost('- one', controller: controller));
    final host = tester.state<_LateHostState>(find.byType(_LateHost));
    controller
      ..focusEditor()
      ..selectSource((base: 5, extent: 5));
    await tester.pump();
    await _type(tester, 'xy');
    await _key(tester, LogicalKeyboardKey.enter);
    await _type(tester, 'z');
    const typed = '- onexy\n- z';
    expect(host.pending, hasLength(4));
    expect(controller.editSelection, (base: 11, extent: 11));
    while (host.pending.isNotEmpty) {
      host.applyOne();
      await tester.pump();
      // The host is behind: the view keeps what was typed and its caret.
      expect(_geometry(tester).source.text, typed);
      expect(controller.editSelection, (base: 11, extent: 11));
    }
    expect(host.markdown, typed);
    await _type(tester, '!');
    host.applyOne();
    await tester.pump();
    expect(host.markdown, '- onexy\n- z!');
    expect(controller.editSelection, (base: 12, extent: 12));
  });

  testWidgets('Backspace and Delete take a picture, a box or a break whole', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    Future<void> deleteAt(
      String markdown,
      int caret,
      LogicalKeyboardKey key,
    ) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _Host(
          markdown,
          controller: controller,
          slotBuilder: (element) => switch (element.tag) {
            'img' => const HtmlSlot.inline(SizedBox(width: 20, height: 10)),
            _ => null,
          },
        ),
      );
      controller
        ..focusEditor()
        ..selectSource((base: caret, extent: caret));
      await tester.pump();
      await _key(tester, key);
    }

    await deleteAt('a ![x](y.png) b', 13, LogicalKeyboardKey.backspace);
    expect(_markdown(tester), 'a  b');
    await deleteAt('a ![x](y.png) b', 2, LogicalKeyboardKey.delete);
    expect(_markdown(tester), 'a  b');
    await deleteAt('- [ ] task', 6, LogicalKeyboardKey.backspace);
    expect(_markdown(tester), '- task');
    await deleteAt('ab\\\ncd', 4, LogicalKeyboardKey.backspace);
    expect(_markdown(tester), 'abcd');
  });

  testWidgets('a click on a paragraph of a picture alone places the caret '
      'before or after it, by the side clicked', (tester) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _Host(
        '![x](y.png)\n\nnext',
        controller: controller,
        slotBuilder: (element) => switch (element.tag) {
          'img' => const HtmlSlot.inline(SizedBox(width: 40, height: 20)),
          _ => null,
        },
      ),
    );
    Future<SourceSelection?> clickAt(double x) async {
      await tester.tapAt(_origin(tester) + Offset(x, 10));
      await tester.pump(const Duration(milliseconds: 500));
      return controller.editSelection;
    }

    expect(await clickAt(10), (base: 0, extent: 0));
    expect(await clickAt(30), (base: 11, extent: 11));
    expect(await clickAt(5), (base: 0, extent: 0));
    expect(await clickAt(200), (base: 11, extent: 11));
    final geometry = _geometry(tester);
    expect(geometry.caretRect(0)?.left, moreOrLessEquals(0, epsilon: 1));
    expect(geometry.caretRect(11)?.left, moreOrLessEquals(40, epsilon: 1));
  });

  testWidgets('a second space is not typed, as it would not show', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host('ab'));
    await _tapAt(tester, 1);
    await _type(tester, '  x  y');
    expect(_markdown(tester), 'a x yb');
  });

  testWidgets('Enter makes empty lines that show, a caret on each', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _Host(
        'abc\n\ndef',
        controller: controller,
        format: const MarkdownFormat(forEditing: true),
      ),
    );
    await _tapAt(tester, 3);
    final def = _geometry(tester).caretRect(5)?.top ?? 0;
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_markdown(tester), 'abc\n\n\n\ndef');
    final first = _geometry(tester).caretRect(5);
    expect(first?.top, greaterThan(19));
    expect(_geometry(tester).caretRect(7)?.top, greaterThan(def));
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_markdown(tester), 'abc\n\n\n\n\n\ndef');
    final second = _geometry(tester).caretRect(7);
    expect(second?.top, greaterThan((first?.top ?? 0) + 19));
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(controller.editSelection, (base: 5, extent: 5));
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(controller.editSelection, (base: 9, extent: 9));
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _type(tester, 'x');
    expect(_markdown(tester), 'abc\n\n\n\nx\n\ndef');
    // A click on an empty line puts the caret on it.
    await _tapAt(tester, 0, line: 1);
    expect(controller.editSelection, (base: 5, extent: 5));
  });

  testWidgets('Shift+Enter at the end of a paragraph shows the break', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _Host(
        'abc\n\ndef',
        controller: controller,
        format: const MarkdownFormat(forEditing: true),
      ),
    );
    await _tapAt(tester, 3);
    await _key(tester, LogicalKeyboardKey.enter, shift: true);
    expect(_markdown(tester), 'abc\\\n\n\ndef');
    expect(controller.editSelection, (base: 5, extent: 5));
    final caret = _geometry(tester).caretRect(5);
    expect(caret?.left, lessThan(2));
    expect(caret?.top, 20);
    expect(_geometry(tester).text.runs.first.text, isNot(contains(r'\')));
    await _type(tester, 'd');
    expect(_markdown(tester), 'abc\\\nd\n\ndef');
    await _key(tester, LogicalKeyboardKey.backspace);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_markdown(tester), 'abc\n\ndef');
  });

  testWidgets('a host keymap names the keys of select all and the clipboard', (
    tester,
  ) async {
    EditCommand? keymap(KeyEvent event) {
      final keyboard = HardwareKeyboard.instance;
      final control = keyboard.isControlPressed;
      return switch (event.logicalKey) {
        LogicalKeyboardKey.keyK when control => EditCommand.selectAll,
        LogicalKeyboardKey.insert when control => EditCommand.copy,
        _ => null,
      };
    }

    await tester.pumpWidget(_Host('abc def', commandOf: keymap));
    await _tapAt(tester, 1);
    Future<void> withControl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await withControl(LogicalKeyboardKey.keyA);
    expect(_state(tester).selection, (base: 1, extent: 1));
    await withControl(LogicalKeyboardKey.keyK);
    expect(_state(tester).selection, (base: 0, extent: 7));
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await withControl(LogicalKeyboardKey.keyC);
    expect(copied, isNull);
    await withControl(LogicalKeyboardKey.insert);
    expect(copied, 'abc def');
  });

  testWidgets('copy and cut give a clipboard the Markdown and its HTML', (
    tester,
  ) async {
    final clipboard = _RecordingClipboard();
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _Host(
        '# Title\n\nsome *text* here',
        controller: controller,
        clipboard: clipboard,
      ),
    );
    await _tapAt(tester, 1);
    controller.selectSource((base: 2, extent: 20));
    await tester.pump();
    Future<void> withControl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await withControl(LogicalKeyboardKey.keyC);
    expect(clipboard.writes, [
      ('Title\n\nsome *text*', '<h1>Title</h1><p>some <em>text</em></p>'),
    ]);
    expect(_markdown(tester), '# Title\n\nsome *text* here');

    await withControl(LogicalKeyboardKey.keyX);
    expect(clipboard.writes.last.$1, 'Title\n\nsome *text*');
    expect(clipboard.writes.last.$2, contains('<em>text</em>'));
    expect(_markdown(tester), '#  here');
  });

  testWidgets('a clipboard that takes no HTML is given none', (tester) async {
    final clipboard = _RecordingClipboard(acceptsHtml: false);
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _Host('abc *def*', controller: controller, clipboard: clipboard),
    );
    await _tapAt(tester, 1);
    controller.selectSource((base: 0, extent: 9));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(clipboard.writes, [('abc *def*', null)]);
  });

  testWidgets('arrows give the caret to a block widget that takes it', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    final entered = <(int, bool)>[];
    const markdown = 'abc\n\n```\nx\n```\n\ndef';
    await tester.pumpWidget(
      _Host(
        markdown,
        controller: controller,
        slotBuilder: (element) => switch (element.tag) {
          'pre' => const HtmlSlot.block(SizedBox(height: 40)),
          _ => null,
        },
        enterSlot: (node, {required down}) {
          entered.add((node, down));
          return true;
        },
      ),
    );
    await _tapAt(tester, 1);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(entered, hasLength(1));
    final (pre, down) = entered.single;
    expect(down, isTrue);
    expect(controller.editSelection, (base: 1, extent: 1));
    controller.leaveSlot(pre, forward: true);
    await tester.pump();
    expect(controller.editSelection, (base: 16, extent: 16));
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(entered.last, (pre, false));
    controller.leaveSlot(pre, forward: false);
    await tester.pump();
    expect(controller.editSelection, (base: 3, extent: 3));
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(controller.editSelection, (base: 2, extent: 2));
    expect(entered, hasLength(2));
  });

  testWidgets('arrows give the caret to a block widget first or last on the '
      'page', (tester) async {
    for (final (markdown, caret, key, down) in [
      ('abc\n\n```\nx\n```', 1, LogicalKeyboardKey.arrowDown, true),
      ('abc\n\n```\nx\n```', 3, LogicalKeyboardKey.arrowRight, true),
      ('```\nx\n```\n\nabc', 12, LogicalKeyboardKey.arrowUp, false),
      ('```\nx\n```\n\nabc', 10, LogicalKeyboardKey.arrowLeft, false),
    ]) {
      final controller = HtmlDocumentController();
      final entered = <bool>[];
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _Host(
          markdown,
          controller: controller,
          slotBuilder: (element) => switch (element.tag) {
            'pre' => const HtmlSlot.block(SizedBox(height: 40)),
            _ => null,
          },
          enterSlot: (node, {required down}) {
            entered.add(down);
            return true;
          },
        ),
      );
      controller
        ..focusEditor()
        ..selectSource((base: caret, extent: caret));
      await tester.pump();
      await _key(tester, key);
      expect(entered, [down], reason: '$key in $markdown');
    }
  });

  testWidgets('keys pressed in a widget standing for an element are its own', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    final inner = FocusNode();
    addTearDown(inner.dispose);
    await tester.pumpWidget(
      _Host(
        'abc\n\n```\nx\n```',
        controller: controller,
        slotBuilder: (element) => switch (element.tag) {
          'pre' => HtmlSlot.block(
            Focus(focusNode: inner, child: const SizedBox(height: 40)),
          ),
          _ => null,
        },
      ),
    );
    await _tapAt(tester, 1);
    inner.requestFocus();
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(controller.editSelection, (base: 1, extent: 1));
    expect(_markdown(tester), 'abc\n\n```\nx\n```');
    // The view's caret is not drawn while the widget has the keys.
    expect(_render(tester).editPaint, isNull);
  });
}

RenderHtmlDocument _render(WidgetTester tester) =>
    tester.renderObject<RenderHtmlDocument>(
      find.descendant(
        of: find.byType(HtmlDocumentView),
        matching: find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString() == '_DocumentRender',
        ),
      ),
    );

EditGeometry _geometry(WidgetTester tester) {
  final render = tester.renderObject<RenderHtmlDocument>(
    find.descendant(
      of: find.byType(HtmlDocumentView),
      matching: find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_DocumentRender',
      ),
    ),
  );
  final geometry = render.editGeometry;
  if (geometry == null) throw StateError('no geometry');
  return geometry;
}
