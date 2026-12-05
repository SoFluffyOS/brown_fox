import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _textStyle = TextStyle(fontSize: 10, color: Color(0xFF000000));
const _sheet = 'p { margin: 0 } pre { margin: 0 }';

Widget _host(Widget child, {double width = 400}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(child: child),
      ),
    ),
  ),
);

RenderHtmlDocument _render(WidgetTester tester) =>
    tester.renderObject(find.byType(HtmlDocumentView));

void main() {
  testWidgets('a view shows a prepared document as it was built, and '
      'leaves it to its host', (tester) async {
    final document = PreparedDocument(
      text: 'one **two** three\n\n- four\n- five',
      format: const MarkdownFormat(),
      styleSheet: _sheet,
      textStyle: _textStyle,
    );
    addTearDown(document.dispose);
    document.prepare();
    expect(document.isPrepared, isTrue);
    final made = document.source.generation;

    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    expect(_render(tester).size.height, greaterThan(0));
    expect(_render(tester).shownText, contains('five'));
    expect(document.source.generation, made);

    // The row scrolls away: the view goes, the document is the host's.
    await tester.pumpWidget(_host(const SizedBox()));
    await tester.pump(RenderHtmlDocument.settleTime);
    document.update('one **two** three\n\n- four\n- five\n- six');

    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    expect(_render(tester).shownText, contains('six'));
  });

  testWidgets('a prepared document grows as a reply streams into it', (
    tester,
  ) async {
    final document = PreparedDocument(
      text: 'first paragraph\n\nsecond',
      format: const MarkdownFormat(),
      textStyle: _textStyle,
    );
    addTearDown(document.dispose);
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    final before = _render(tester).size.height;

    document.update('first paragraph\n\nsecond paragraph');
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    // While the text grows the document is kept, and each update builds
    // only what changed.
    final made = document.source.generation;
    document.update('first paragraph\n\nsecond paragraph\n\nthird');
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    expect(_render(tester).shownText, contains('third'));
    expect(_render(tester).size.height, greaterThan(before));
    expect(document.source.generation, made);
  });

  testWidgets('widgets stand in for the elements of a prepared document as '
      'it grows', (tester) async {
    final document = PreparedDocument(
      text: 'one\n\n```\ncode\n```',
      format: const MarkdownFormat(),
      textStyle: _textStyle,
    );
    addTearDown(document.dispose);
    HtmlSlot? slots(HtmlSlotElement element) => switch (element.tag) {
      'pre' => HtmlSlot.block(
        SizedBox(key: ValueKey(element.text), height: 30),
      ),
      _ => null,
    };
    await tester.pumpWidget(
      _host(HtmlDocumentView.prepared(document, slotBuilder: slots)),
    );
    expect(find.byKey(const ValueKey('code\n')), findsOneWidget);

    document.update('one\n\n```\ncode\n```\n\ntwo\n\n```\nmore\n```');
    await tester.pumpWidget(
      _host(HtmlDocumentView.prepared(document, slotBuilder: slots)),
    );
    expect(find.byKey(const ValueKey('code\n')), findsOneWidget);
    expect(find.byKey(const ValueKey('more\n')), findsOneWidget);
  });

  testWidgets('a prepared document shows at another width', (tester) async {
    final document = PreparedDocument(
      text: List.filled(40, 'word').join(' '),
      format: const MarkdownFormat(),
      textStyle: _textStyle,
    );
    addTearDown(document.dispose);
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    final wide = _render(tester).size;

    await tester.pumpWidget(
      _host(HtmlDocumentView.prepared(document), width: 100),
    );
    final narrow = _render(tester).size;
    expect(narrow.width, 100);
    expect(narrow.height, greaterThan(wide.height));
  });

  testWidgets('a prepared document is styled by its own text style', (
    tester,
  ) async {
    PreparedDocument sized(double size) => PreparedDocument(
      text: 'text',
      textStyle: TextStyle(fontSize: size),
    );
    final small = sized(10);
    final large = sized(20);
    addTearDown(small.dispose);
    addTearDown(large.dispose);
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(small)));
    final smallHeight = _render(tester).size.height;
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(large)));
    expect(_render(tester).size.height, greaterThan(smallHeight));

    large.setStyle(textStyle: const TextStyle(fontSize: 10));
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(large)));
    expect(_render(tester).size.height, smallHeight);
  });

  testWidgets('a released prepared document is made again when shown', (
    tester,
  ) async {
    final document = PreparedDocument(text: '<p>one</p>');
    addTearDown(document.dispose);
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    await tester.pumpWidget(_host(const SizedBox()));
    document.release();
    expect(document.isPrepared, isFalse);

    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    expect(_render(tester).shownText, 'one');
  });

  testWidgets('a view of its own markup after a prepared document makes '
      'its own', (tester) async {
    final document = PreparedDocument(text: '<p>prepared</p>');
    addTearDown(document.dispose);
    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    await tester.pumpWidget(_host(const HtmlDocumentView(html: '<p>own</p>')));
    expect(_render(tester).shownText, 'own');
    expect(_render(tester).source, isNot(same(document.source)));
    document.update('<p>still</p>');
    expect(document.text, '<p>still</p>');
  });
}
