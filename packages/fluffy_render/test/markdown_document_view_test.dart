import 'dart:typed_data';

import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'streamed_markdown.dart';

const _style =
    'p { margin: 0 0 4px } pre { margin: 0 } '
    'table { border-collapse: collapse } td, th { border: 1px solid #999 }';

const _markdown = MarkdownFormat();

Widget _host(Widget child) => Directionality(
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
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  ),
);

/// How often each code block's widget was made, by its text.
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
  Widget build(BuildContext context) => Text(widget.text);
}

HtmlSlot? _codeSlots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(_Code(element.text)),
  'input' => const HtmlSlot.inline(SizedBox(width: 8, height: 8)),
  _ => null,
};

RenderHtmlDocument _render(WidgetTester tester, Key key) =>
    tester.renderObject<RenderHtmlDocument>(
      find.descendant(
        of: find.byKey(key),
        matching: find.byType(HtmlDocumentView),
      ),
    );

/// The boxes of a laid-out view's page and where its widgets stand.
List<String> _layout(RenderHtmlDocument render) {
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
  setUp(_mounts.clear);

  testWidgets('a view shows Markdown as the elements GitHub writes', (
    tester,
  ) async {
    const key = ValueKey('view');
    await tester.pumpWidget(
      _host(
        const KeyedSubtree(
          key: key,
          child: HtmlDocumentView(
            html: '# Title\n\n- [x] done\n\n```dart\nmain() {}\n```\n',
            format: _markdown,
            styleSheet: _style,
            slotBuilder: _codeSlots,
          ),
        ),
      ),
    );
    final render = _render(tester, key);
    final arena = render.document.arena;
    final tags = [
      for (var node = 0; node < arena.length; node++)
        if (arena.isElement(node)) arena.atoms.resolve(arena.tagAtom[node]),
    ];
    expect(tags, containsAllInOrder(['h1', 'ul', 'li', 'input', 'pre']));
    expect(_mounts, {'main() {}\n': 1});
  });

  testWidgets('every step of a streamed Markdown reply shows as the whole '
      'reply does, keeping the widgets of the blocks before the change', (
    tester,
  ) async {
    const streamedKey = ValueKey('streamed');
    const wholeKey = ValueKey('whole');
    const reply = '$streamedReply\n$streamedReply';
    var kept = 0;
    FluffyDocument? before;
    for (var end = 11; end < reply.length + 11; end += 11) {
      final text = reply.substring(0, end.clamp(0, reply.length));
      await tester.pumpWidget(
        _host(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KeyedSubtree(
                key: streamedKey,
                child: HtmlDocumentView(
                  html: text,
                  format: _markdown,
                  styleSheet: _style,
                  slotBuilder: _codeSlots,
                ),
              ),
              KeyedSubtree(
                key: wholeKey,
                child: HtmlDocumentView(
                  // A new view each step builds the page whole.
                  key: ValueKey(end),
                  html: text,
                  format: _markdown,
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
      expect(_layout(streamed), _layout(whole), reason: text);
      // The document an update builds on stays the same object.
      if (identical(streamed.document, before)) kept++;
      before = streamed.document;
    }
    expect(kept, greaterThan(reply.length ~/ 11 ~/ 2));
  });

  testWidgets('words typed in the middle of a long page keep its nodes and '
      'draw as the page built whole does', (tester) async {
    const editedKey = ValueKey('edited');
    const wholeKey = ValueKey('whole');
    final paragraphs = [
      for (var index = 0; index < 60; index++)
        'Paragraph $index with *some* text and `code` in it.',
    ];
    var text = paragraphs.join('\n\n');
    final at = text.indexOf('Paragraph 30') + 'Paragraph 30'.length;
    var nodes = -1;
    for (var step = 0; step < 6; step++) {
      text = '${text.substring(0, at)} word$step${text.substring(at)}';
      await tester.pumpWidget(
        _host(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RepaintBoundary(
                key: editedKey,
                child: HtmlDocumentView(
                  html: text,
                  format: _markdown,
                  styleSheet: _style,
                ),
              ),
              RepaintBoundary(
                key: wholeKey,
                child: HtmlDocumentView(
                  key: ValueKey(step),
                  html: text,
                  format: _markdown,
                  styleSheet: _style,
                ),
              ),
            ],
          ),
        ),
      );
      final edited = _render(tester, editedKey);
      expect(_layout(edited), _layout(_render(tester, wholeKey)));
      if (step > 0) expect(edited.document.arena.length, nodes);
      nodes = edited.document.arena.length;
      expect(
        await _pixels(tester, editedKey),
        await _pixels(tester, wholeKey),
      );
    }
    expect(_render(tester, editedKey).bandCount, greaterThan(1));
  });
}
