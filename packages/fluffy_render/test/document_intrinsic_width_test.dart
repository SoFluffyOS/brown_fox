import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A mention chip, 150px wide, in place of each element of class `chip`.
HtmlSlot? chips(HtmlSlotElement element) => switch (element.classes) {
  final classes when classes.contains('chip') => const HtmlSlot.inline(
    SizedBox(width: 150, height: 10),
  ),
  _ => null,
};

/// A document view reports the widths of what it shows, as a browser's
/// shrink-to-fit reads them: max-content, the widest line unwrapped, and
/// min-content, the widest piece that cannot break. In the test font each
/// letter is as wide as the font is tall, 10px here, and the view's body has no
/// margins.
void main() {
  Widget host(Widget child, {double maxWidth = 300}) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      ),
    ),
  );

  RenderHtmlDocument renderOf(WidgetTester tester) =>
      tester.renderObject<RenderHtmlDocument>(find.byType(HtmlDocumentView));

  double widthOf(WidgetTester tester) =>
      tester.getSize(find.byType(HtmlDocumentView)).width;

  group('intrinsic widths', () {
    testWidgets('IntrinsicWidth hugs a short message', (tester) async {
      await tester.pumpWidget(
        host(
          const IntrinsicWidth(
            child: HtmlDocumentView(html: '<!doctype html><p>ok</p>'),
          ),
        ),
      );
      expect(widthOf(tester), 20);
      final render = renderOf(tester);
      expect(render.getMaxIntrinsicWidth(double.infinity), 20);
      expect(render.getMinIntrinsicWidth(double.infinity), 20);
    });

    testWidgets("the page's margins, padding and width count", (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html:
                '<!doctype html><style>html { margin: 0 3px; '
                'padding: 0 2px } body { padding: 0 4px }</style><p>ok</p>',
          ),
        ),
      );
      final render = renderOf(tester);
      expect(render.getMaxIntrinsicWidth(double.infinity), 20 + 6 + 4 + 8);
      expect(render.getMinIntrinsicWidth(double.infinity), 20 + 6 + 4 + 8);
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html:
                '<!doctype html><style>body { width: 100px } '
                'html { width: 50% }</style><p>ok</p>',
          ),
        ),
      );
      expect(renderOf(tester).getMaxIntrinsicWidth(double.infinity), 100);
      expect(renderOf(tester).getMinIntrinsicWidth(double.infinity), 100);
    });

    testWidgets('min-content is the longest word, max-content the line', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>a longestword b</p>',
          ),
        ),
      );
      final render = renderOf(tester);
      expect(render.getMinIntrinsicWidth(double.infinity), 110);
      expect(render.getMaxIntrinsicWidth(double.infinity), 150);
    });

    testWidgets('a line break ends the widest line', (tester) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>hello there<br>x</p>',
          ),
        ),
      );
      final render = renderOf(tester);
      expect(render.getMaxIntrinsicWidth(double.infinity), 110);
      expect(render.getMinIntrinsicWidth(double.infinity), 50);
    });

    testWidgets('a pre line and a picture cannot break', (tester) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html:
                '<!doctype html><style>pre { font: 10px monospace }</style>'
                '<pre>one two three\nx</pre><p>a b</p>',
          ),
        ),
      );
      final render = renderOf(tester);
      expect(render.getMinIntrinsicWidth(double.infinity), 130);
      expect(render.getMaxIntrinsicWidth(double.infinity), 130);
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>a <img width="120" height="10"> b</p>',
          ),
        ),
      );
      expect(
        renderOf(tester).getMinIntrinsicWidth(double.infinity),
        greaterThanOrEqualTo(120),
      );
    });

    testWidgets('inline code counts', (tester) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html:
                '<!doctype html><style>code { font: 10px monospace }</style>'
                '<p>a <code>longcodeword</code></p>',
          ),
        ),
      );
      final render = renderOf(tester);
      expect(render.getMinIntrinsicWidth(double.infinity), 120);
      expect(render.getMaxIntrinsicWidth(double.infinity), 140);
    });

    testWidgets('an inline widget counts in both widths', (tester) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>hi <span class="chip"></span></p>',
            slotBuilder: chips,
          ),
        ),
      );
      final render = renderOf(tester);
      expect(render.getMinIntrinsicWidth(double.infinity), 150);
      expect(render.getMaxIntrinsicWidth(double.infinity), 30 + 150);
    });

    testWidgets('a Markdown chat message with a mention, code and a hard '
        'break', (tester) async {
      await tester.pumpWidget(
        host(
          const IntrinsicWidth(
            child: HtmlDocumentView(
              html: 'hi <span class="chip"></span> `x`  \nsecond line here',
              format: MarkdownFormat(),
              styleSheet: 'code { font: 10px monospace }',
              slotBuilder: chips,
            ),
          ),
          maxWidth: 400,
        ),
      );
      // "second line here" is 160 wide, "hi [chip] x" 30 + 150 + 20.
      expect(widthOf(tester), 200);
      expect(renderOf(tester).getMinIntrinsicWidth(double.infinity), 150);
    });

    testWidgets('a block widget fills what it is given and is never asked '
        'for its widths', (tester) async {
      await tester.pumpWidget(
        host(
          IntrinsicWidth(
            child: HtmlDocumentView(
              html: '<!doctype html><p>ok</p><pre>code</pre>',
              slotBuilder: (element) => switch (element.tag) {
                'pre' => HtmlSlot.block(
                  LayoutBuilder(
                    builder: (context, constraints) =>
                        const SizedBox(height: 20),
                  ),
                ),
                _ => null,
              },
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(widthOf(tester), 300);
    });

    testWidgets('a page let go of at rest still answers', (tester) async {
      await tester.pumpWidget(
        host(const HtmlDocumentView(html: '<!doctype html><p>a bc def</p>')),
      );
      await tester.pump();
      final render = renderOf(tester);
      expect(render.source.isLoaded, isFalse);
      expect(render.getMaxIntrinsicWidth(double.infinity), 80);
      expect(render.getMinIntrinsicWidth(double.infinity), 30);
      // The page made again to measure is let go of again.
      expect(render.source.isLoaded, isFalse);
    });

    testWidgets('widths are measured once until the content changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const IntrinsicWidth(
            child: HtmlDocumentView(html: '<!doctype html><p>ok</p>'),
          ),
        ),
      );
      final render = renderOf(tester);
      final measured = render.widthsMeasured;
      expect(measured, greaterThan(0));
      for (var round = 0; round < 3; round++) {
        render.markNeedsLayout();
        await tester.pump();
        render
          ..getMaxIntrinsicWidth(double.infinity)
          ..getMinIntrinsicWidth(double.infinity);
      }
      expect(render.widthsMeasured, measured);
      await tester.pumpWidget(
        host(
          const IntrinsicWidth(
            child: HtmlDocumentView(html: '<!doctype html><p>okay</p>'),
          ),
        ),
      );
      expect(render.widthsMeasured, measured + 1);
      expect(widthOf(tester), 40);
    });
  });
}
