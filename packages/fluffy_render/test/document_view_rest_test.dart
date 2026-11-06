import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A page too long to be let go of at rest keeps its document, but not the
/// native paragraphs its picture was drawn from: a chat of long replies
/// held up to the pool's bound of them for each.
void main() {
  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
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

  final rows = [
    '<p><a href="#first">first</a></p>',
    for (var row = 0; row < 400; row++)
      '<p>row $row of a page longer than a chat reply</p>',
  ].join();

  testWidgets('a long page at rest keeps no paragraphs', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      host(HtmlDocumentView(html: rows, onLinkTap: tapped.add)),
    );
    expect(rows.length, greaterThan(DocumentSource.releasableLength));
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    expect(render.source.isLoaded, isTrue);
    expect(render.document.layout.paragraphs.length, greaterThan(0));
    await tester.pump(RenderHtmlDocument.settleTime);
    expect(render.source.isLoaded, isTrue);
    expect(render.document.layout.paragraphs.length, 0);
    // What it shows still answers.
    final topLeft = tester.getTopLeft(find.byType(HtmlDocumentView));
    await tester.tapAt(topLeft + const Offset(5, 15));
    expect(tapped, ['#first']);
  });
  testWidgets('a page let go of at rest draws its text straight into its '
      'picture', (tester) async {
    // A widget keeps the document a while, so what it holds can be read.
    await tester.pumpWidget(
      host(
        HtmlDocumentView(
          html: '<p>one <b>two</b> three</p><pre>code</pre><p>four</p>',
          slotBuilder: (element) => switch (element.tag) {
            'pre' => const HtmlSlot.block(SizedBox(height: 10)),
            _ => null,
          },
        ),
      ),
    );
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    expect(render.source.isLoaded, isTrue);
    expect(render.recordedBytes, greaterThan(0));
    // Recording each paragraph's text on its own, to play it back into the
    // page's picture, was work and memory the page let go of kept.
    expect(render.document.layout.pictures.length, 0);
    await tester.pump(RenderHtmlDocument.settleTime);
    expect(render.source.isLoaded, isFalse);
  });

  testWidgets('a long page keeps its paragraphs\' text recorded', (
    tester,
  ) async {
    await tester.pumpWidget(host(HtmlDocumentView(html: rows)));
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    expect(render.document.layout.pictures.length, greaterThan(0));
  });
}
