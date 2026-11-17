import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style = 'p { margin: 0 } pre { margin: 0 }';

Widget _host(
  Widget child, {
  double width = 400,
  Widget Function(Widget page)? around,
}) {
  final page = Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: SingleChildScrollView(child: child),
    ),
  );
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 10,
          height: 2,
          color: Color(0xFF000000),
        ),
        child: around?.call(page) ?? page,
      ),
    ),
  );
}

HtmlSlot? _preAsBox(HtmlSlotElement element, double height) =>
    switch (element.tag) {
      'pre' => HtmlSlot.block(
        SizedBox(key: const ValueKey('pre'), height: height),
      ),
      _ => null,
    };

void main() {
  testWidgets('lays the page out again when the platform loads fonts', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(html: '<p>one</p>', styleSheet: _style),
      ),
    );
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    final fonts = render.source.document.layout.text.fonts;
    final before = fonts.version;

    // What the web engine sends once a fallback face it fetched arrives.
    await PaintingBinding.instance.handleSystemMessage(const {
      'type': 'fontsChange',
    });
    await tester.pump();

    expect(fonts.version, greaterThan(before));
    expect(find.byType(HtmlDocumentView), findsOneWidget);
  });

  testWidgets('is as tall as its text, in the host text style', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '<p>one</p><p>two</p>',
          styleSheet: _style,
        ),
      ),
    );
    final size = tester.getSize(find.byType(HtmlDocumentView));
    expect(size.width, 400);
    // Two lines of a 10px font 2 lines high.
    expect(size.height, 40);
  });

  testWidgets('reads out the text it shows, not what the widgets show', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>one <b>two</b></p><pre>hidden</pre><p>three</p>',
          slotBuilder: (element) => _preAsBox(element, 10),
        ),
      ),
    );
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    expect(render.shownText, 'one two\nthree');
    expect(find.semantics.byLabel('one two'), findsOne);
    expect(find.semantics.byLabel('three'), findsOne);
    expect(find.semantics.byLabel('hidden'), findsNothing);
    semantics.dispose();
  });

  testWidgets('views share their styles, each page styled as its own', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            HtmlDocumentView(
              key: ValueKey('a'),
              html: '<p class="big">one</p>',
              styleSheet: '$_style .big { font-size: 20px }',
            ),
            HtmlDocumentView(
              key: ValueKey('b'),
              html: '<p class="small">one</p><p class="big">two</p>',
              styleSheet: '$_style .small { font-size: 5px; line-height: 4px }',
            ),
          ],
        ),
      ),
    );
    final first = tester.renderObject<RenderHtmlDocument>(
      find.byKey(const ValueKey('a')),
    );
    final second = tester.renderObject<RenderHtmlDocument>(
      find.byKey(const ValueKey('b')),
    );
    expect(
      identical(first.document.styles.pool, second.document.styles.pool),
      isTrue,
    );
    expect(
      identical(first.document.layout.text, second.document.layout.text),
      isTrue,
    );
    // 20px at line-height 2; then 4px and the default 20px line.
    expect(first.size.height, 40);
    expect(second.size.height, 24);
  });

  testWidgets('at rest a small page lets its document go and still answers', (
    tester,
  ) async {
    final tapped = <String>[];
    final height = ValueNotifier<double>(10);
    addTearDown(height.dispose);
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>see <a href="x">link</a></p><pre></pre><p>end</p>',
          styleSheet: _style,
          onLinkTap: tapped.add,
          slotBuilder: (element) => switch (element.tag) {
            'pre' => HtmlSlot.block(
              ValueListenableBuilder<double>(
                valueListenable: height,
                builder: (context, value, _) => SizedBox(height: value),
              ),
            ),
            _ => null,
          },
        ),
      ),
    );
    // A page with widgets is let go of once they had time to settle.
    await tester.pump(Duration.zero);
    expect(
      tester
          .renderObject<RenderHtmlDocument>(find.byType(HtmlDocumentView))
          .source
          .isLoaded,
      isTrue,
    );
    await tester.pump(RenderHtmlDocument.settleTime);
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    expect(render.source.isLoaded, isFalse);
    expect(render.shownText, 'see link\nend');
    expect(
      render,
      paints..something((method, arguments) => method == #drawPicture),
    );
    await tester.tapAt(const Offset(50, 10));
    expect(tapped, ['x']);
    expect(render.source.isLoaded, isFalse);
    expect(
      render.find('link').single.bounds,
      const Rect.fromLTRB(40, 4.5, 80, 14.5),
    );
    height.value = 30;
    await tester.pump();
    expect(tester.getSize(find.byType(HtmlDocumentView)).height, 70);
    await tester.pump(RenderHtmlDocument.settleTime);
  });

  testWidgets('a fragment is laid out in standards mode', (tester) async {
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html:
              '<table style="border-spacing:0"><tr><td style="padding:0">'
              'x</td></tr></table>',
        ),
      ),
    );
    // In quirks mode a table keeps the medium font, 16px, and its line.
    expect(tester.getSize(find.byType(HtmlDocumentView)).height, 20);
  });

  testWidgets('a block slot fills its line and is as tall as its widget', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>one</p><pre><code>x = 1</code></pre><p>two</p>',
          styleSheet: '$_style pre { margin: 5px 0 }',
          slotBuilder: (element) => _preAsBox(element, 50),
        ),
      ),
    );
    final slot = tester.getRect(find.byKey(const ValueKey('pre')));
    expect(slot, const Rect.fromLTWH(0, 25, 400, 50));
    expect(tester.getSize(find.byType(HtmlDocumentView)).height, 100);
  });

  testWidgets('a slot that changes size moves what follows it', (
    tester,
  ) async {
    final height = ValueNotifier<double>(30);
    addTearDown(height.dispose);
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<pre></pre><p>after</p>',
          styleSheet: _style,
          slotBuilder: (element) => switch (element.tag) {
            'pre' => HtmlSlot.block(
              ValueListenableBuilder<double>(
                valueListenable: height,
                builder: (context, value, _) => SizedBox(height: value),
              ),
            ),
            _ => null,
          },
        ),
      ),
    );
    expect(tester.getSize(find.byType(HtmlDocumentView)).height, 50);
    height.value = 70;
    await tester.pump();
    expect(tester.getSize(find.byType(HtmlDocumentView)).height, 90);
  });

  testWidgets('an inline slot stands on the line among the text', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>ab<code>cd</code>ef</p>',
          styleSheet: _style,
          slotBuilder: (element) => switch (element.tag) {
            'code' => const HtmlSlot.inline(
              SizedBox(key: ValueKey('chip'), width: 30, height: 10),
            ),
            _ => null,
          },
        ),
      ),
    );
    final chip = tester.getRect(find.byKey(const ValueKey('chip')));
    // After two 10px glyphs.
    expect(chip.left, 20);
    expect(chip.width, 30);
    expect(chip.bottom, lessThanOrEqualTo(20));
  });

  testWidgets('the builder sees the element, its attributes and its text', (
    tester,
  ) async {
    final seen = <String>[];
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html:
              '<pre><code class="language-dart x">var a = 1;\n</code></pre>'
              '<p>t <code>inline</code></p>',
          slotBuilder: (element) {
            if (element.tag != 'code') return null;
            seen.add(
              '${element.parent?.tag}|${element.classes.join(',')}|'
              '${element.text}|${element.isInside('pre')}',
            );
            return const HtmlSlot.inline(SizedBox(width: 1, height: 1));
          },
        ),
      ),
    );
    expect(seen, [
      'pre|language-dart,x|var a = 1;\n|true',
      'p||inline|false',
    ]);
  });

  testWidgets('a slot in a closed <details> is not shown', (tester) async {
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<details><summary>more</summary><pre></pre></details>',
          slotBuilder: (element) => _preAsBox(element, 50),
        ),
      ),
    );
    final slot = tester.renderObject<RenderBox>(
      find.byKey(const ValueKey('pre')),
    );
    expect((slot.parentData as HtmlSlotParentData?)?.shown, isFalse);
    // Laid out all the same, for what reads its size.
    expect(slot.hasSize, isTrue);
    expect(tester.getSize(find.byType(HtmlDocumentView)).height, 20);
  });

  testWidgets('tapping a link calls back with its href', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>see <a href="docs/guide.md">the guide</a></p>',
          styleSheet: _style,
          onLinkTap: tapped.add,
        ),
      ),
    );
    await tester.tapAt(const Offset(60, 10));
    await tester.tapAt(const Offset(10, 10));
    expect(tapped, ['docs/guide.md']);
  });

  testWidgets('the cursor is a hand over a link', (tester) async {
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '<p>see <a href="x">link</a></p>',
          styleSheet: _style,
        ),
      ),
    );
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    render.hitTestSelf(const Offset(50, 10));
    expect(render.cursor, SystemMouseCursors.click);
    render.hitTestSelf(const Offset(10, 10));
    expect(render.cursor, MouseCursor.defer);
  });

  group('selection', () {
    late List<String> copied;

    setUp(() {
      copied = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add((call.arguments as Map)['text'] as String);
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    Widget selectable(Widget child) => _host(
      child,
      around: (page) => Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => SelectableRegion(
              selectionControls: emptyTextSelectionControls,
              child: page,
            ),
          ),
        ],
      ),
    );

    Widget document() => HtmlDocumentView(
      html: '<p>first line</p><pre><code>code</code></pre><p>last</p>',
      styleSheet: _style,
      slotBuilder: (element) => switch (element.tag) {
        'pre' => HtmlSlot.block(Text(element.text)),
        _ => null,
      },
    );

    Future<void> copy(WidgetTester tester) async {
      Actions.invoke(
        tester.element(find.byType(HtmlDocumentView)),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
    }

    testWidgets('a page at rest is selected and copied as before', (
      tester,
    ) async {
      await tester.pumpWidget(selectable(document()));
      await tester.pump(Duration.zero);
      await tester.pump(RenderHtmlDocument.settleTime);
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      expect(render.source.isLoaded, isFalse);
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      await copy(tester);
      expect(copied, ['first line\ncode\nlast']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('select all copies the text and the widgets\' text in '
        'reading order', (tester) async {
      await tester.pumpWidget(selectable(document()));
      await tester.pump();
      final region = tester.state<SelectableRegionState>(
        find.byType(SelectableRegion),
      );
      await tester.tapAt(const Offset(5, 5));
      region.selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      await copy(tester);
      expect(copied, ['first line\ncode\nlast']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('the room an inline box\'s padding takes is not copied as '
        'spaces', (tester) async {
      await tester.pumpWidget(
        selectable(
          const HtmlDocumentView(
            html:
                '<p>Use <code style="padding: 2px 6px">save</code> now, '
                '<span style="margin: 0 8px">then</span>quit.</p>',
            styleSheet: _style,
          ),
        ),
      );
      await tester.pump();
      final region = tester.state<SelectableRegionState>(
        find.byType(SelectableRegion),
      );
      await tester.tapAt(const Offset(5, 5));
      region.selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      await copy(tester);
      expect(copied, ['Use save now, thenquit.']);
      expect(
        tester
            .renderObject<RenderHtmlDocument>(find.byType(HtmlDocumentView))
            .shownText,
        'Use save now, thenquit.',
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('a drag selects from the page through the widget and on', (
      tester,
    ) async {
      await tester.pumpWidget(selectable(document()));
      await tester.pump();
      final gesture = await tester.startGesture(
        const Offset(61, 10),
        kind: PointerDeviceKind.mouse,
      );
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(const Offset(21, 50));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await copy(tester);
      expect(copied, ['line\ncode\nla']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('a drag over text moved by translate selects what is drawn '
        'there, and paints the selection over it', (tester) async {
      await tester.pumpWidget(
        selectable(
          const HtmlDocumentView(
            html: '<p>first line</p><p class="moved">moved line</p>',
            styleSheet: '$_style .moved { translate: 200px 0; }',
          ),
        ),
      );
      await tester.pump();
      final gesture = await tester.startGesture(
        const Offset(201, 30),
        kind: PointerDeviceKind.mouse,
      );
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(const Offset(251, 30));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await copy(tester);

      expect(copied, ['moved']);
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      final selected = <Rect>[];
      expect(
        render,
        paints..everything((method, arguments) {
          if (method == #drawRect) {
            selected.add(arguments[0] as Rect);
          }
          return true;
        }),
      );
      expect(selected, isNotEmpty);
      expect(selected.first.left, greaterThanOrEqualTo(200));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('the selection is painted under the selected text', (
      tester,
    ) async {
      await tester.pumpWidget(selectable(document()));
      await tester.pump();
      final region = tester.state<SelectableRegionState>(
        find.byType(SelectableRegion),
      );
      region.selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      expect(render, paints..rect(color: const Color(0x663390FF)));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
}
