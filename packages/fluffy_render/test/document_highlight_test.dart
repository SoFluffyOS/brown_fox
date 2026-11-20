import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The block of the Markdown at [offset], as an editor's cursor asks.
final class _BlockAt implements DocumentHighlight {
  const _BlockAt(this.offset);

  final int offset;

  @override
  int nodeIn(FluffyDocument document, DocumentBuilder? builder) {
    if (builder is! MarkdownDocument) return DocumentArena.noNode;
    final map = builder.sourceMap;
    if (map == null) return DocumentArena.noNode;
    return map.blockAt(offset);
  }

  @override
  bool operator ==(Object other) => other is _BlockAt && other.offset == offset;

  @override
  int get hashCode => offset.hashCode;
}

final String _markdown = [
  '# Title',
  for (var index = 0; index < 60; index++) 'Paragraph $index.',
].join('\n\n');

Widget _host({
  required String markdown,
  required HtmlDocumentController controller,
  required ScrollController scroll,
  DocumentHighlight? highlight,
  HighlightStyle highlightStyle = const HighlightStyle.boxModel(),
  HtmlSlotBuilder? slotBuilder,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(400, 300)),
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: SingleChildScrollView(
            controller: scroll,
            child: HtmlDocumentView(
              html: markdown,
              format: const MarkdownFormat(),
              styleSheet: 'p { margin: 0 0 10px }',
              controller: controller,
              highlight: highlight,
              highlightStyle: highlightStyle,
              slotBuilder: slotBuilder,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('outlines the block the highlight names, and none without', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(markdown: _markdown, controller: controller, scroll: scroll),
    );
    expect(controller.highlightRect, isNull);

    final offset = _markdown.indexOf('Paragraph 2.');
    await tester.pumpWidget(
      _host(
        markdown: _markdown,
        controller: controller,
        scroll: scroll,
        highlight: _BlockAt(offset),
      ),
    );
    final rect = controller.highlightRect;
    expect(rect, isNotNull);
    final third = controller.highlightRect ?? Rect.zero;
    expect(third.height, greaterThan(0));
    expect(third.width, 400);

    await tester.pumpWidget(
      _host(
        markdown: _markdown,
        controller: controller,
        scroll: scroll,
        highlight: _BlockAt(_markdown.indexOf('Paragraph 3.')),
      ),
    );
    final fourth = controller.highlightRect ?? Rect.zero;
    expect(fourth.top, greaterThan(third.bottom));
  });

  testWidgets('follows its text through an edit above it', (tester) async {
    final controller = HtmlDocumentController();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final highlight = _BlockAt(_markdown.indexOf('Paragraph 5.'));
    await tester.pumpWidget(
      _host(
        markdown: _markdown,
        controller: controller,
        scroll: scroll,
        highlight: highlight,
      ),
    );
    final before = controller.highlightRect ?? Rect.zero;

    final edited = _markdown.replaceFirst(
      'Paragraph 0.',
      'Paragraph 0 grown\n\nby a new paragraph.',
    );
    await tester.pumpWidget(
      _host(
        markdown: edited,
        controller: controller,
        scroll: scroll,
        highlight: _BlockAt(edited.indexOf('Paragraph 4.')),
      ),
    );
    final after = controller.highlightRect ?? Rect.zero;
    expect(after.top, closeTo(before.top, 0.5));
  });

  testWidgets('reveals the highlight only when it is off screen', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        markdown: _markdown,
        controller: controller,
        scroll: scroll,
        highlight: _BlockAt(_markdown.indexOf('Paragraph 1.')),
      ),
    );
    controller.revealHighlight();
    await tester.pump();
    expect(scroll.offset, 0);

    await tester.pumpWidget(
      _host(
        markdown: _markdown,
        controller: controller,
        scroll: scroll,
        highlight: _BlockAt(_markdown.indexOf('Paragraph 50.')),
      ),
    );
    controller.revealHighlight();
    await tester.pump();
    final rect = controller.highlightRect ?? Rect.zero;
    expect(scroll.offset, greaterThan(0));
    expect(rect.top, greaterThanOrEqualTo(scroll.offset));
    expect(rect.bottom, lessThanOrEqualTo(scroll.offset + 300));

    final shown = scroll.offset;
    controller.revealHighlight();
    await tester.pump();
    expect(scroll.offset, shown);
  });

  testWidgets('draws over a block drawn by a widget', (tester) async {
    final controller = HtmlDocumentController();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const markdown = 'Intro\n\n```\ncode\n```\n';
    await tester.pumpWidget(
      _host(
        markdown: markdown,
        controller: controller,
        scroll: scroll,
        highlight: _BlockAt(markdown.indexOf('code')),
        slotBuilder: (element) => switch (element.tag) {
          'pre' => const HtmlSlot.block(
            SizedBox(height: 40, child: ColoredBox(color: Color(0xFF00FF00))),
          ),
          _ => null,
        },
      ),
    );
    final rect = controller.highlightRect ?? Rect.zero;
    expect(rect.height, 40);
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    expect(
      render,
      paints
        ..rect(color: const Color(0xFF00FF00))
        ..rect(color: BoxModelOverlay().contentColor),
    );
  });

  group('as a line indicator', () {
    const bar = Color(0x99336699);
    const tint = Color(0x0A112233);
    const style = HighlightStyle.indicator(barColor: bar, tintColor: tint);

    testWidgets('draws a tint over the block and a bar in the gutter, not the '
        'box model', (tester) async {
      final controller = HtmlDocumentController();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          markdown: _markdown,
          controller: controller,
          scroll: scroll,
          highlight: _BlockAt(_markdown.indexOf('Paragraph 2.')),
          highlightStyle: style,
        ),
      );
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      final rect = controller.highlightRect ?? Rect.zero;
      expect(rect.height, greaterThan(0));
      expect(
        render,
        paints
          ..rrect(color: tint)
          ..rrect(color: bar),
      );
      expect(
        render,
        isNot(paints..rect(color: BoxModelOverlay().contentColor)),
      );
    });

    testWidgets('puts the bar left of the page and as tall as the block', (
      tester,
    ) async {
      final controller = HtmlDocumentController();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          markdown: _markdown,
          controller: controller,
          scroll: scroll,
          highlight: _BlockAt(_markdown.indexOf('Paragraph 2.')),
          highlightStyle: style,
        ),
      );
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      final rect = controller.highlightRect ?? Rect.zero;
      final bars = <RRect>[];
      expect(
        render,
        paints..something((name, arguments) {
          if (name != #drawRRect) return false;
          final paint = arguments[1] as Paint;
          if (paint.color.toARGB32() != bar.toARGB32()) return false;
          bars.add(arguments[0] as RRect);
          return true;
        }),
      );
      expect(bars, hasLength(1));
      expect(bars.single.right, lessThanOrEqualTo(0));
      expect(bars.single.width, 2);
      expect(bars.single.top, closeTo(rect.top, 0.5));
      expect(bars.single.bottom, closeTo(rect.bottom, 0.5));
    });

    testWidgets('reveals the block only when it is off screen, and none '
        'without a highlight', (tester) async {
      final controller = HtmlDocumentController();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          markdown: _markdown,
          controller: controller,
          scroll: scroll,
          highlight: _BlockAt(_markdown.indexOf('Paragraph 1.')),
          highlightStyle: style,
        ),
      );
      controller.revealHighlight();
      await tester.pump();
      expect(scroll.offset, 0);

      await tester.pumpWidget(
        _host(
          markdown: _markdown,
          controller: controller,
          scroll: scroll,
          highlight: _BlockAt(_markdown.indexOf('Paragraph 50.')),
          highlightStyle: style,
        ),
      );
      controller.revealHighlight();
      await tester.pump();
      final rect = controller.highlightRect ?? Rect.zero;
      expect(scroll.offset, greaterThan(0));
      expect(rect.bottom, lessThanOrEqualTo(scroll.offset + 300));

      await tester.pumpWidget(
        _host(
          markdown: _markdown,
          controller: controller,
          scroll: scroll,
          highlightStyle: style,
        ),
      );
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      expect(render, isNot(paints..rrect(color: tint)));
    });
  });

  testWidgets('finds where any block of the page is', (tester) async {
    final controller = HtmlDocumentController();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(markdown: _markdown, controller: controller, scroll: scroll),
    );
    final builder = controller.builder;
    final map = switch (builder) {
      final MarkdownDocument markdown => markdown.sourceMap,
      _ => null,
    };
    if (map == null) {
      fail('the page has no source map');
    }

    final second = controller.rectOf(
      map.blockAt(_markdown.indexOf('Paragraph 2.')),
    );
    final last = controller.rectOf(
      map.blockAt(_markdown.indexOf('Paragraph 59.')),
    );

    expect(second, isNotNull);
    expect(last?.top, greaterThan(300), reason: 'below the window, laid out');
    expect(last?.top, greaterThan(second?.bottom ?? double.infinity));
    expect(controller.rectOf(DocumentArena.noNode), isNull);
  });
}
