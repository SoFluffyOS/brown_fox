import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _page =
    '<p id="a" style="margin:0;height:20px;font-size:10px">one two three</p>'
    '<p id="b" style="margin:0;height:20px;font-size:10px">four <b>five</b> six</p>';

void main() {
  group('selecting with the pointer', () {
    test('a drag selects across paragraphs, read back line by line', () {
      final doc = layoutHtml(_page);
      final controller = InteractionController(doc);
      controller.pointerDown(41, 5, 0);
      controller.pointerMove(90, 12, 0);
      controller.pointerMove(31, 25, 0);
      controller.pointerUp(31, 25, 0);
      expect(controller.selection.text, 'two three\nfou');
    });

    test('dragging backwards selects the same text', () {
      final doc = layoutHtml(_page);
      final controller = InteractionController(doc);
      controller.pointerDown(31, 25, 0);
      controller.pointerMove(41, 5, 0);
      controller.pointerUp(41, 5, 0);
      expect(controller.selection.text, 'two three\nfou');
    });

    test('a drag past the end of the text selects up to it', () {
      final doc = layoutHtml(_page);
      final controller = InteractionController(doc);
      controller.pointerDown(101, 25, 0);
      controller.pointerMove(300, 300, 0);
      controller.pointerUp(300, 300, 0);
      expect(controller.selection.text, 'six');
    });

    test('a double click selects a word, a triple click the paragraph', () {
      final doc = layoutHtml(_page);
      final controller = InteractionController(doc);
      controller.pointerDown(55, 25, 0, clickCount: 2);
      controller.pointerUp(55, 25, 0, clickCount: 2);
      expect(controller.selection.text, 'five');
      controller.pointerDown(55, 25, 0, clickCount: 3);
      controller.pointerUp(55, 25, 0, clickCount: 3);
      expect(controller.selection.text, 'four five six');
    });

    test('a shift click grows the selection; a plain click clears it', () {
      final doc = layoutHtml(_page);
      final controller = InteractionController(doc);
      controller.pointerDown(1, 5, 0);
      controller.pointerUp(1, 5, 0);
      controller.pointerDown(31, 5, 0, extend: true);
      controller.pointerUp(31, 5, 0);
      expect(controller.selection.text, 'one');
      controller.pointerDown(61, 5, 0);
      controller.pointerUp(61, 5, 0);
      expect(controller.selection.isEmpty, isTrue);
    });

    test('selecting text in a link does not follow it', () {
      final doc = layoutHtml(
        '<a href="/x" style="display:block;font-size:10px">a long link</a>',
      );
      final followed = <String>[];
      final controller = InteractionController(doc, onNavigate: followed.add);
      controller.pointerDown(1, 5, 0);
      controller.pointerMove(41, 5, 0);
      controller.pointerUp(41, 5, 0);
      expect(controller.selection.text, 'a lo');
      expect(followed, isEmpty);
      controller.pointerDown(1, 5, 0);
      controller.pointerUp(1, 5, 0);
      expect(followed, ['/x']);
    });

    test('pressing a field leaves the page selection', () {
      final doc = layoutHtml(
        '$_page<input id="f" style="display:block;margin:0;height:20px">',
      );
      final controller = InteractionController(doc);
      controller.selection.selectAll();
      expect(controller.selection.isEmpty, isFalse);
      final field = doc.layout.borderBoxInDocument(doc.byId('f'));
      controller.pointerDown(field.left + 5, field.top + 5, 0);
      expect(controller.selection.isEmpty, isTrue);
    });

    test('user-select: none text is left out', () {
      final doc = layoutHtml(
        '$_page<p style="margin:0;font-size:10px;user-select:none">menu</p>',
      );
      final controller = InteractionController(doc);
      controller.pointerDown(5, 45, 0, clickCount: 2);
      expect(controller.selection.isEmpty, isTrue);
      controller.selection.selectAll();
      expect(controller.selection.text, 'one two three\nfour five six');
    });

    test('select all takes in every block', () {
      final doc = layoutHtml(_page);
      final selection = InteractionController(doc).selection..selectAll();
      expect(selection.text, 'one two three\nfour five six');
    });
  });

  test('script hears of the selection in the offsets of the text data', () {
    final doc = layoutHtml(
      '<p id="p" style="margin:0;font-size:10px">one   \n  two</p>',
    );
    final mirror = _Mirror();
    doc.scripts = mirror;
    final controller = InteractionController(doc);
    controller.pointerDown(45, 5, 0, clickCount: 2);
    final text = doc.arena.firstChildIdx[doc.byId('p')];
    expect(mirror.selected, [(text, 9, text, 12)]);
    controller.pointerDown(300, 300, 0);
    expect(mirror.cleared, 1);
  });

  test('what script selects is drawn and read back', () {
    final doc = layoutHtml(_page);
    final source = _Source();
    doc.scripts = source;
    final controller = InteractionController(doc)..connectScripts();
    final b = doc.byId('b');
    source.listener?.call((node: b, offset: 0), (node: b, offset: 3));
    expect(controller.selection.text, 'four five six');
    final text = doc.arena.firstChildIdx[doc.byId('a')];
    source.listener?.call((node: text, offset: 4), (node: text, offset: 7));
    expect(controller.selection.text, 'two');
    source.listener?.call(null, null);
    expect(controller.selection.isEmpty, isTrue);
  });

  test('the selection is painted behind its text', () async {
    final doc = layoutHtml(
      '<p style="margin:0;font-size:10px;color:transparent">aaaa bbbb</p>',
    );
    final controller = InteractionController(doc);
    controller.pointerDown(51, 5, 0, clickCount: 2);
    final pixels = await renderPixels(doc, width: 120, height: 20);
    expect(pixels.at(55, 5), ControlPainter.pageSelectionColor);
    expect(pixels.at(85, 5), ControlPainter.pageSelectionColor);
    expect(pixels.at(45, 5), 0xFFFFFFFF);
    expect(pixels.at(5, 5), 0xFFFFFFFF);
  });

  test('the selection is as tall as its line, and its text turns white, as '
      'Chrome draws it', () async {
    final doc = layoutHtml(
      '<p style="margin:0;font:10px/20px Ahem;color:black">aaaa bbbb</p>',
    );
    final controller = InteractionController(doc);
    controller.pointerDown(51, 10, 0, clickCount: 2);
    final pixels = await renderPixels(doc, width: 120, height: 20);
    // The line is 20px tall, the glyphs 10px in its middle.
    expect(pixels.at(55, 1), ControlPainter.pageSelectionColor);
    expect(pixels.at(55, 10), ControlPainter.selectedTextColor);
    expect(pixels.at(5, 10), 0xFF000000);
  });

  test('::selection sets the highlight, and the text keeps its own color '
      'unless the rule sets one', () async {
    final doc = layoutHtml(
      '<style>#a::selection{background:#ff0}#b::selection{background:#0f0;'
      'color:#f00}</style>'
      '<p id="a" style="margin:0;font:10px/20px Ahem;color:black">aaaa</p>'
      '<p id="b" style="margin:0;font:10px/20px Ahem;color:black">bbbb</p>',
    );
    final controller = InteractionController(doc);
    controller.selection.selectAll();
    final pixels = await renderPixels(doc, width: 120, height: 40);
    expect(pixels.at(15, 1), 0xFFFFFF00);
    expect(pixels.at(15, 10), 0xFF000000);
    expect(pixels.at(15, 21), 0xFF00FF00);
    expect(pixels.at(15, 30), 0xFFFF0000);
  });

  test('a selection that goes on past a line highlights its break as a '
      'space after its text, and none after the last', () async {
    final doc = layoutHtml(
      '<p style="margin:0;font:10px/20px Ahem">aa<br>bb</p>'
      '<p style="margin:0;font:10px/20px Ahem">cc</p>',
    );
    final controller = InteractionController(doc);
    controller.selection.selectAll();
    final pixels = await renderPixels(doc, width: 120, height: 70);
    expect(pixels.at(25, 1), ControlPainter.pageSelectionColor);
    expect(pixels.at(25, 21), ControlPainter.pageSelectionColor);
    expect(pixels.at(35, 21), 0xFFFFFFFF);
    expect(pixels.at(25, 41), 0xFFFFFFFF);
  });

  test('::selection draws its text-shadow under the selected text', () async {
    final doc = layoutHtml(
      '<style>p::selection{background:#fff;color:#000;'
      'text-shadow:3px 0 #f00}</style>'
      '<p style="margin:0;font:10px/20px Ahem;color:black">a a</p>',
    );
    final controller = InteractionController(doc);
    controller.selection.selectAll();
    final pixels = await renderPixels(doc, width: 120, height: 40);
    expect(pixels.at(5, 10), 0xFF000000);
    expect(pixels.at(11, 10), 0xFFFF0000);
    expect(pixels.at(16, 10), 0xFFFFFFFF);
  });

  test('a script selection of an element skips text that is not laid in a '
      'line', () {
    final doc = layoutHtml(
      '<div id="d"><style>p{}</style><p>seen text</p>\n</div>',
    );
    final source = _Source();
    doc.scripts = source;
    final controller = InteractionController(doc)..connectScripts();
    final d = doc.byId('d');
    source.listener?.call((node: d, offset: 0), (node: d, offset: 3));
    expect(controller.selection.text, 'seen text');
  });

  test('a page in dark colours gets a deeper selection', () async {
    final doc = layoutHtml(
      '<p style="margin:0;font-size:10px;color:transparent">aaaa bbbb</p>',
    );
    doc.setEnvironment(
      const MediaEnvironment(width: 400, height: 600, darkDefaults: true),
    );
    final controller = InteractionController(doc);
    controller.pointerDown(51, 5, 0, clickCount: 2);
    final pixels = await renderPixels(doc, width: 120, height: 20);
    expect(pixels.at(55, 5), ControlPainter.darkSelectionColor);
    expect(pixels.at(45, 5), 0xFF121212);
  });

  test(
    'a page that keeps its light colours keeps the light selection',
    () async {
      final doc = layoutHtml(
        '<p style="margin:0;font-size:10px;color:transparent">aaaa bbbb</p>',
        css: 'body { background: #fff }',
      );
      doc.setEnvironment(
        const MediaEnvironment(width: 400, height: 600, darkDefaults: true),
      );
      final controller = InteractionController(doc);
      controller.pointerDown(51, 5, 0, clickCount: 2);
      final pixels = await renderPixels(doc, width: 120, height: 20);
      expect(pixels.at(55, 5), ControlPainter.pageSelectionColor);
    },
  );

  group('the keyboard', () {
    Future<InteractionController> show(WidgetTester tester) async {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString(_page);
      late InteractionController interaction;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 200,
            child: HtmlView(
              document: document,
              onInteraction: (controller) => interaction = controller,
            ),
          ),
        ),
      );
      return interaction;
    }

    testWidgets('dragging a selection past the bottom scrolls the page', (
      tester,
    ) async {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString(
        [
          for (var line = 0; line < 60; line++)
            '<p style="margin:0">line $line</p>',
        ].join(),
      );
      final view = HtmlViewportController();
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
                controller: view,
                onInteraction: (controller) => interaction = controller,
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.startGesture(
        const Offset(1, 5),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(const Offset(40, 150));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(view.scrollY, greaterThan(100));
      final lines = interaction.selection.text.split('\n');
      expect(lines.length, greaterThan(15));
      await mouse.up();
      final stopped = view.scrollY;
      await tester.pump(const Duration(milliseconds: 300));
      expect(view.scrollY, stopped);
    });

    testWidgets(
      'select all and copy put the page text on the clipboard',
      (tester) async {
        final copied = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add((call.arguments as Map)['text'] as String);
            }
            return null;
          },
        );
        final interaction = await show(tester);
        await tester.tapAt(const Offset(150, 150));
        final command = switch (defaultTargetPlatform) {
          TargetPlatform.macOS => LogicalKeyboardKey.metaLeft,
          _ => LogicalKeyboardKey.controlLeft,
        };
        await tester.sendKeyDownEvent(command);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(command);
        expect(interaction.selection.isEmpty, isFalse);
        expect(copied, ['one two three\nfour five six']);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }),
    );
  });
}

final class _Mirror implements ScriptHost, SelectionHost {
  final List<(int, int, int, int)> selected = [];
  var cleared = 0;

  @override
  void userSelected(int anchor, int anchorOffset, int focus, int focusOffset) =>
      selected.add((anchor, anchorOffset, focus, focusOffset));

  @override
  void userClearedSelection() => cleared++;

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}

  @override
  void invokeListeners(DomEvent event) {}

  @override
  void invokeWindowListeners(DomEvent event) {}
}

final class _Source implements ScriptHost, SelectionSource {
  void Function(BoundaryPoint? anchor, BoundaryPoint? focus)? listener;

  @override
  void listenForScriptSelection(
    void Function(BoundaryPoint? anchor, BoundaryPoint? focus)? value,
  ) => listener = value;

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}

  @override
  void invokeListeners(DomEvent event) {}

  @override
  void invokeWindowListeners(DomEvent event) {}
}
