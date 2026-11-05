import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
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
}
