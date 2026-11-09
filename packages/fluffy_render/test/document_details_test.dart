import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style = 'body { margin: 0 } p, details { margin: 0 }';

const _details =
    '<details><summary>More</summary><p>Hidden</p></details><p>After</p>';

/// Shows [html] in a view 400 pixels wide, in a font whose line is 20
/// pixels tall.
Widget _page(String html, {DocumentFormat? format, Key? key}) => Directionality(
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
            key: key,
            html: html,
            format: format,
            styleSheet: _style,
          ),
        ),
      ),
    ),
  ),
);

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlDocumentView)).height;

/// Clicks the summary, on the page's first line.
Future<void> _clickSummary(WidgetTester tester) async {
  await tester.tapAt(
    tester.getTopLeft(find.byType(HtmlDocumentView)) + const Offset(30, 10),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a click on a summary opens its details, and another closes '
      'them', (tester) async {
    await tester.pumpWidget(_page(_details));
    await tester.pump();
    expect(_height(tester), 40);

    await _clickSummary(tester);
    expect(_height(tester), 60);

    await _clickSummary(tester);
    expect(_height(tester), 40);
    expect(tester.takeException(), isNull);
  });

  testWidgets('details written in Markdown open on a click', (tester) async {
    const markdown =
        '<details>\n<summary>More</summary>\n\nHidden\n\n</details>\n\n'
        'After\n';
    await tester.pumpWidget(_page(markdown, format: const MarkdownFormat()));
    await tester.pump();
    final closed = _height(tester);

    await _clickSummary(tester);

    expect(_height(tester), greaterThan(closed));
  });

  testWidgets('details opened stay open once the view lets its page go at '
      'rest and draws it again', (tester) async {
    await tester.pumpWidget(_page(_details));
    await tester.pump();
    await _clickSummary(tester);
    await tester.pump(const Duration(seconds: 2));

    final render = tester.renderObject<RenderHtmlDocument>(
      find.descendant(
        of: find.byType(HtmlDocumentView),
        matching: find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString() == '_DocumentRender',
        ),
      ),
    );
    render.source.release();
    render.markNeedsLayout();
    await tester.pump();

    expect(_height(tester), 60);
  });

  testWidgets('details opened stay open as the page after them changes', (
    tester,
  ) async {
    const key = ValueKey('page');
    await tester.pumpWidget(_page(_details, key: key));
    await tester.pump();
    await _clickSummary(tester);
    expect(_height(tester), 60);

    await tester.pumpWidget(_page('$_details<p>More after</p>', key: key));
    await tester.pump();

    expect(_height(tester), 80);
  });

  testWidgets('details the page wrote open close on a click', (tester) async {
    await tester.pumpWidget(
      _page(
        '<details open><summary>More</summary><p>Shown</p></details>'
        '<p>After</p>',
      ),
    );
    await tester.pump();
    expect(_height(tester), 60);

    await _clickSummary(tester);

    expect(_height(tester), 40);
  });
}
