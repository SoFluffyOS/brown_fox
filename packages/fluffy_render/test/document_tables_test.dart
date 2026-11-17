import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _markdown =
    'Intro line\n\n'
    '| Name | Qty |\n| :--- | ---: |\n| Apple | **3** |\n| Pear | 12 |\n\n'
    'After the table.\n';

Widget _page(
  HtmlDocumentController controller, {
  String markdown = _markdown,
  HtmlSlotBuilder? slotBuilder,
  String styleSheet = '',
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 10, height: 2, color: Color(0xFF000000)),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          child: HtmlDocumentView(
            html: markdown,
            format: const MarkdownFormat(),
            controller: controller,
            slotBuilder: slotBuilder,
            styleSheet: styleSheet,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('tableAt finds the table under a point and its box', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));

    final box = tester.getRect(find.byType(HtmlDocumentView));
    expect(controller.tableAt(const Offset(5, 2)), isNull);

    DocumentTable? found;
    for (var y = 5.0; y < box.height && found == null; y += 4) {
      found = controller.tableAt(Offset(10, y));
    }
    expect(found, isNotNull);
    final table = found;
    if (table == null) return;
    expect(table.rect.top, greaterThan(10));
    expect(table.rect.width, greaterThan(20));
    expect(table.rect.contains(table.rect.center), isTrue);
    expect(controller.tableAt(table.rect.center)?.node, table.node);
    expect(controller.tableAt(Offset(10, table.rect.bottom + 40)), isNull);
  });

  testWidgets('tableContent reads the rendered cells of the table', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));
    final table = _firstTable(controller, tester);

    final content = controller.tableContentOf(table);
    expect(content?.toTabSeparated(), 'Name\tQty\nApple\t3\nPear\t12');
    expect(content?.toHtml(), contains('<strong>3</strong>'));
    expect(content?.toHtml(), contains('text-align:right'));
  });

  testWidgets('the Markdown of the table comes from the source map', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));
    final table = _firstTable(controller, tester);

    final builder = controller.builder;
    expect(builder, isA<MarkdownDocument>());
    if (builder is! MarkdownDocument) return;
    expect(
      builder.sourceMap?.markdownOf(table.node),
      '| Name | Qty |\n| :--- | ---: |\n| Apple | **3** |\n| Pear | 12 |',
    );
  });

  testWidgets('a page let go of at rest still answers', (tester) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));
    final before = _firstTable(controller, tester);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));

    final after = controller.tableAt(before.rect.center);
    expect(after?.rect, before.rect);
    expect(controller.tableContentOf(after ?? before)?.rows.length, 3);

    // Reading the table made the page again; it answers where it was.
    expect(controller.tableAt(before.rect.center)?.rect, before.rect);
    expect(controller.tableAt(before.rect.center)?.node, before.node);
  });

  testWidgets('layouts tell when the page was laid out again', (tester) async {
    final controller = HtmlDocumentController();
    var heard = 0;
    controller.layouts.addListener(() => heard++);
    await tester.pumpWidget(_page(controller));
    await tester.pump();
    final first = heard;
    expect(first, greaterThan(0));

    await tester.pumpWidget(
      _page(controller, markdown: 'Taller\n\n$_markdown'),
    );
    await tester.pump();
    expect(heard, greaterThan(first));
  });

  testWidgets('a table under a widget of the host is still found', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _page(
        controller,
        markdown: '$_markdown\n```\ncode\n```\n',
        slotBuilder: (element) => switch (element.tag) {
          'pre' => const HtmlSlot.block(SizedBox(height: 20)),
          _ => null,
        },
      ),
    );

    expect(_firstTable(controller, tester).rect.height, greaterThan(10));
  });

  testWidgets('a table moved by translate is found where it is drawn', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(
      _page(controller, styleSheet: 'table { translate: 100px 0; }'),
    );

    DocumentTable? found;
    for (var y = 5.0; y < 300 && found == null; y += 4) {
      found = controller.tableAt(Offset(110, y));
    }

    expect(found, isNotNull);
    expect(found?.rect.left, 100);
    expect(controller.tableAt(Offset(5, found?.rect.center.dy ?? 0)), isNull);
  });
}

DocumentTable _firstTable(
  HtmlDocumentController controller,
  WidgetTester tester,
) {
  final box = tester.getRect(find.byType(HtmlDocumentView));
  for (var y = 5.0; y < box.height; y += 4) {
    if (controller.tableAt(Offset(10, y)) case final table?) {
      return table;
    }
  }
  fail('no table found');
}
