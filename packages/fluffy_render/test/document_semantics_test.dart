import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style = 'body { margin: 0 } p, h1, h2, pre, ul { margin: 0 }';

Widget _host(
  Widget child, {
  ScrollController? controller,
  bool selectable = false,
}) {
  final page = Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: SingleChildScrollView(controller: controller, child: child),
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
        child: switch (selectable) {
          true => Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (context) => SelectableRegion(
                  selectionControls: emptyTextSelectionControls,
                  child: page,
                ),
              ),
            ],
          ),
          false => page,
        },
      ),
    ),
  );
}

SemanticsNode _byLabel(String label) =>
    find.semantics.byLabel(label).evaluate().single;

SemanticsNode _documentNode(WidgetTester tester) =>
    tester.getSemantics(find.byType(HtmlDocumentView));

/// Every node under [node] a screen reader moves through, in the order it
/// reads them.
List<SemanticsNode> _readOrder(SemanticsNode node) => [
  for (final child in node.debugListChildrenInOrder(
    DebugSemanticsDumpOrder.traversalOrder,
  )) ...[child, ..._readOrder(child)],
];

/// The labels a screen reader reads out on the page, in order.
List<String> _labels(WidgetTester tester) {
  final document = _documentNode(tester);
  return [
    for (final node in [document, ..._readOrder(document)])
      if (node.label.isNotEmpty) node.label,
  ];
}

/// Whether [labels], joined, read [parts] in this order.
bool _readsInOrder(List<String> labels, List<String> parts) {
  final text = labels.join('\n');
  var from = 0;
  for (final part in parts) {
    final at = text.indexOf(part, from);
    if (at < 0) return false;
    from = at + part.length;
  }
  return true;
}

HtmlSlot? _copyButtons(HtmlSlotElement element, void Function() onCopy) =>
    switch (element.tag) {
      'pre' => HtmlSlot.block(
        SizedBox(
          height: 30,
          child: Semantics(
            container: true,
            button: true,
            label: 'Copy',
            onTap: onCopy,
            child: const SizedBox.expand(),
          ),
        ),
      ),
      _ => null,
    };

void main() {
  testWidgets('every block of text is read, in the order of the page', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html:
              '<h1>Title</h1><p>First <b>bold</b> words.</p>'
              '<ul><li>one</li><li>two</li></ul>'
              '<h2>Part</h2><p>Last words.</p>',
          styleSheet: _style,
        ),
      ),
    );
    expect(
      _readsInOrder(_labels(tester), [
        'Title',
        'First bold words.',
        'one',
        'two',
        'Part',
        'Last words.',
      ]),
      isTrue,
      reason: '${_labels(tester)}',
    );
    semantics.dispose();
  });

  testWidgets('text below the fold is read as well as what shows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final html = [
      for (var index = 0; index < 200; index++) '<p>paragraph $index</p>',
    ].join();
    await tester.pumpWidget(
      _host(HtmlDocumentView(html: html, styleSheet: _style)),
    );
    final labels = _labels(tester);
    expect(
      _readsInOrder(labels, [
        for (var index = 0; index < 200; index++) 'paragraph $index',
      ]),
      isTrue,
    );
    semantics.dispose();
  });

  testWidgets('a widget in the page keeps its own semantics and actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var copies = 0;
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>before</p><pre>code</pre><p>after</p>',
          styleSheet: _style,
          slotBuilder: (element) => _copyButtons(element, () => copies++),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Copy')),
      matchesSemantics(
        label: 'Copy',
        isButton: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Copy'));
    expect(copies, 1);
    expect(_readsInOrder(_labels(tester), ['before', 'after']), isTrue);
    semantics.dispose();
  });

  testWidgets('the text read out follows a change of the page', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(html: '<p>old words</p>', styleSheet: _style),
      ),
    );
    expect(_readsInOrder(_labels(tester), ['old words']), isTrue);
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(html: '<p>new words</p>', styleSheet: _style),
      ),
    );
    await tester.pump();
    final labels = _labels(tester);
    expect(_readsInOrder(labels, ['new words']), isTrue, reason: '$labels');
    expect(labels.join().contains('old words'), isFalse, reason: '$labels');
    semantics.dispose();
  });

  testWidgets('a page in a selection area reads its text and its widgets', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        selectable: true,
        HtmlDocumentView(
          html: '<p>before</p><pre>code</pre><p>after</p>',
          styleSheet: _style,
          slotBuilder: (element) => _copyButtons(element, () {}),
        ),
      ),
    );
    expect(
      _readsInOrder(_labels(tester), ['before', 'after']),
      isTrue,
      reason: '${_labels(tester)}',
    );
    expect(find.bySemanticsLabel('Copy'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a page edited where it shows reads the text as edited', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final editing = DocumentEditing(onChange: (_) {}, blinks: false);
    Widget page(String markdown) => _host(
      HtmlDocumentView(
        html: markdown,
        format: const MarkdownFormat(),
        styleSheet: _style,
        editing: editing,
      ),
    );
    await tester.pumpWidget(page('# Notes\n\nfirst line'));
    expect(_readsInOrder(_labels(tester), ['Notes', 'first line']), isTrue);
    await tester.pumpWidget(page('# Notes\n\nfirst line edited'));
    await tester.pump();
    final labels = _labels(tester);
    expect(
      _readsInOrder(labels, ['Notes', 'first line edited']),
      isTrue,
      reason: '$labels',
    );
    semantics.dispose();
  });

  testWidgets('headings read as headings, with their level', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '<h1>Title</h1><p>Body</p><h3>Small</h3>',
          styleSheet: _style,
        ),
      ),
    );
    expect(
      _byLabel('Title'),
      matchesSemantics(label: 'Title', isHeader: true),
    );
    expect(_byLabel('Title').getSemanticsData().headingLevel, 1);
    expect(
      _byLabel('Small'),
      matchesSemantics(label: 'Small', isHeader: true),
    );
    expect(_byLabel('Small').getSemanticsData().headingLevel, 3);
    expect(
      _byLabel('Body'),
      matchesSemantics(label: 'Body'),
    );
    semantics.dispose();
  });

  testWidgets('a link reads as a link in its sentence, and a tap follows it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final followed = <String>[];
    await tester.pumpWidget(
      _host(
        HtmlDocumentView(
          html: '<p>See <a href="https://a.example/">the docs</a> now.</p>',
          styleSheet: _style,
          onLinkTap: followed.add,
        ),
      ),
    );
    expect(_labels(tester), ['See', 'the docs', 'now.']);
    final link = _byLabel('the docs');
    expect(
      link,
      matchesSemantics(
        label: 'the docs',
        isLink: true,
        hasTapAction: true,
      ),
    );
    expect(link.getSemanticsData().linkUrl, Uri.parse('https://a.example/'));
    tester.semantics.tap(find.semantics.byLabel('the docs'));
    expect(followed, ['https://a.example/']);
    semantics.dispose();
  });

  testWidgets('a picture reads as its alt text', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html: '<p>Logo: <img alt="A brown fox" width="20" height="20"></p>',
          styleSheet: _style,
        ),
      ),
    );
    expect(
      _byLabel('A brown fox'),
      matchesSemantics(label: 'A brown fox', isImage: true),
    );
    semantics.dispose();
  });

  testWidgets('a widget scrolled near gets its own semantics back', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final html = [
      for (var index = 0; index < 60; index++)
        '<p>paragraph $index</p><pre>code $index</pre>',
    ].join();
    await tester.pumpWidget(
      _host(
        controller: controller,
        HtmlDocumentView(
          html: html,
          styleSheet: _style,
          slotBuilder: (element) => _copyButtons(element, () {}),
        ),
      ),
    );
    await tester.pump();
    // Far below what shows, the last widget is read as its element's text.
    expect(find.semantics.byLabel('code 59'), findsOne);
    final copiesAtTop = find.semantics.byLabel('Copy').evaluate().length;
    expect(copiesAtTop, lessThan(60));
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    final copies = find.semantics.byLabel('Copy');
    final bottomCopy = copies.evaluate().any(
      (node) => node.rect.isFinite && node.transform != null,
    );
    expect(bottomCopy, isTrue);
    expect(find.semantics.byLabel('code 0'), findsOne);
    expect(find.semantics.byLabel('code 59'), findsNothing);
    semantics.dispose();
  });
}
