import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'streamed_markdown.dart';

const _style =
    'p { margin: 0 0 4px } pre { margin: 0 } '
    'table { border-collapse: collapse } td, th { border: 1px solid #999 }';

Widget _host(Widget child, {Widget Function(Widget page)? around}) {
  final page = Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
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

/// How often each code block's widget was built, by its text.
final Map<String, int> _builds = {};
final Map<String, int> _mounts = {};

class _Code extends StatefulWidget {
  const _Code(this.text);

  final String text;

  @override
  State<_Code> createState() => _CodeState();
}

class _CodeState extends State<_Code> {
  @override
  void initState() {
    super.initState();
    _mounts.update(widget.text, (count) => count + 1, ifAbsent: () => 1);
  }

  @override
  Widget build(BuildContext context) {
    _builds.update(widget.text, (count) => count + 1, ifAbsent: () => 1);
    return Text(widget.text);
  }
}

HtmlSlot? _codeSlots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(_Code(element.text)),
  'input' => const HtmlSlot.inline(SizedBox(width: 8, height: 8)),
  _ => null,
};

RenderHtmlDocument _render(WidgetTester tester, [Key? key]) =>
    tester.renderObject<RenderHtmlDocument>(switch (key) {
      null => find.byType(HtmlDocumentView),
      final key => find.descendant(
        of: find.byKey(key),
        matching: find.byType(HtmlDocumentView),
      ),
    });

/// The boxes of a laid-out view's page and where its widgets stand.
List<String> _layout(RenderHtmlDocument render) {
  // A small page lets its document go once drawn; made again, it lays out
  // as it did.
  final document = render.document..pump(render.size.width, 600);
  final engine = document.layout;
  final arena = document.arena;
  final slots = <String>[];
  var child = render.firstChild;
  while (child != null) {
    final data = child.parentData;
    if (data is! HtmlSlotParentData) break;
    slots.add('slot ${data.node} ${data.offset} ${data.shown}');
    child = data.nextSibling;
  }
  return [
    'size ${render.size}',
    for (var node = 0; node < arena.length; node++)
      if (arena.isElement(node))
        '$node ${arena.atoms.resolve(arena.tagAtom[node])} '
            '${engine.borderBoxInDocument(node)}',
    ...slots,
  ];
}

Future<Uint8List> _pixels(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(key),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData();
    image.dispose();
    return data?.buffer.asUint8List() ?? Uint8List(0);
  });
  return bytes ?? Uint8List(0);
}

void main() {
  setUp(() {
    _builds.clear();
    _mounts.clear();
  });

  testWidgets('an update keeps the nodes and widgets of the blocks before '
      'the change', (tester) async {
    const head = '<p>one</p>\n<pre><code>first\n</code></pre>\n';
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '$head<p>tw',
          styleSheet: _style,
          slotBuilder: _codeSlots,
        ),
      ),
    );
    final render = _render(tester);
    final document = render.document;
    final paragraph = document.arena.firstChildIdx[document.byTag('body')];
    final style = document.arena.styleId[paragraph];
    expect(_mounts, {'first\n': 1});
    final builds = _builds['first\n'];
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '$head<p>two</p>\n<pre><code>second</code></pre>\n',
          styleSheet: _style,
          slotBuilder: _codeSlots,
        ),
      ),
    );
    expect(identical(render.document, document), isTrue);
    expect(document.arena.firstChildIdx[document.byTag('body')], paragraph);
    expect(document.arena.styleId[paragraph], style);
    // The kept code block's widget was neither made again nor built.
    expect(_mounts, {'first\n': 1, 'second': 1});
    expect(_builds['first\n'], builds);
    expect(render.shownText, 'one\ntwo');
  });

  testWidgets('a page that changes before its body is made again whole', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '<p>one</p><pre><code>a</code></pre>',
          styleSheet: _style,
          slotBuilder: _codeSlots,
        ),
      ),
    );
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html:
              '<style>p { color: red }</style><p>one</p>'
              '<pre><code>a</code></pre>',
          styleSheet: _style,
          slotBuilder: _codeSlots,
        ),
      ),
    );
    expect(_render(tester).shownText, 'one');
    expect(find.text('a'), findsOneWidget);
  });

  testWidgets('a selection in the blocks before the change stays', (
    tester,
  ) async {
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
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    Widget page(String html) => _host(
      HtmlDocumentView(
        html: html,
        styleSheet: _style,
        slotBuilder: _codeSlots,
      ),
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
    // A widget after the paragraph keeps its text a piece of its own.
    const head = '<p>first line</p>\n<pre><code>c</code></pre>\n';
    await tester.pumpWidget(page('$head<p>se'));
    await tester.pump();
    final gesture = await tester.startGesture(
      const Offset(61, 10),
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(gesture.removePointer);
    await tester.pump();
    await gesture.moveTo(const Offset(95, 10));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pumpWidget(page('$head<p>second line</p>\n<p>third</p>'));
    await tester.pump();
    Actions.invoke(
      tester.element(find.byType(HtmlDocumentView)),
      CopySelectionTextIntent.copy,
    );
    await tester.pump();
    expect(copied, ['line']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('every step of a streamed reply shows as the whole page does', (
    tester,
  ) async {
    const streamedKey = ValueKey('streamed');
    const wholeKey = ValueKey('whole');
    // Twice the reply, so the page grows past a band.
    final steps = streamedHtml(
      reply: '$streamedReply\n$streamedReply',
      stride: 11,
    );
    for (var step = 0; step < steps.length; step++) {
      final html = steps[step];
      await tester.pumpWidget(
        _host(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RepaintBoundary(
                key: streamedKey,
                child: HtmlDocumentView(
                  html: html,
                  styleSheet: _style,
                  slotBuilder: _codeSlots,
                ),
              ),
              RepaintBoundary(
                key: wholeKey,
                child: HtmlDocumentView(
                  // A new view each step parses the page whole.
                  key: ValueKey(step),
                  html: html,
                  styleSheet: _style,
                  slotBuilder: _codeSlots,
                ),
              ),
            ],
          ),
        ),
      );
      final streamed = _render(tester, streamedKey);
      final whole = _render(tester, wholeKey);
      expect(_layout(streamed), _layout(whole), reason: html);
      if (step % 6 == 0 || step == steps.length - 1) {
        expect(
          await _pixels(tester, streamedKey),
          await _pixels(tester, wholeKey),
          reason: html,
        );
      }
    }
    expect(_render(tester, streamedKey).bandCount, greaterThan(0));
  });
}
