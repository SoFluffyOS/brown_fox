import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _markdown = 'A *word* here\n\n```\ncode\n```\n';

Widget _page(HtmlDocumentController controller) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: DefaultTextStyle(
      style: const TextStyle(
        fontSize: 10,
        height: 2,
        color: Color(0xFF000000),
      ),
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: SelectableRegion(
                  selectionControls: emptyTextSelectionControls,
                  child: HtmlDocumentView(
                    html: _markdown,
                    format: const MarkdownFormat(),
                    styleSheet: 'p { margin: 0 } pre { margin: 0 }',
                    controller: controller,
                    slotBuilder: (element) => switch (element.tag) {
                      'pre' => HtmlSlot.block(Text(element.text)),
                      _ => null,
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

String _selectedMarkdown(HtmlDocumentController controller) {
  final range = controller.selection;
  final builder = controller.builder;
  if (range == null || builder is! MarkdownDocument) return '';
  final map = builder.sourceMap;
  if (map == null) return '';
  return map.markdownBetween(
    range.start.node,
    range.start.offset,
    range.end.node,
    range.end.offset,
  );
}

void main() {
  testWidgets('without a selection there is no range', (tester) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));
    expect(controller.selection, isNull);
    expect(controller.builder, isA<MarkdownDocument>());
  });

  testWidgets('select all runs from the first text to the last widget', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    await tester.pump();

    expect(_selectedMarkdown(controller), _markdown.trimRight());
  });

  testWidgets('a selection dragged in a paragraph maps to its Markdown', (
    tester,
  ) async {
    final controller = HtmlDocumentController();
    await tester.pumpWidget(_page(controller));
    final origin = tester.getTopLeft(find.byType(HtmlDocumentView));
    final gesture = await tester.startGesture(
      origin + const Offset(31, 10),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(origin + const Offset(101, 10));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(_selectedMarkdown(controller), '*word* her');
  });
}
