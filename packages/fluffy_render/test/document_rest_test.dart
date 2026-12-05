import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _textStyle = TextStyle(fontSize: 10, color: Color(0xFF000000));
const _reply =
    'one **two** [three](#three)\n\n'
    '| a | b |\n| - | - |\n| 1 | 2 |\n\n'
    '```\ncode\n```\n\nfour';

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

HtmlSlot? _slots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(SizedBox(key: ValueKey(element.text), height: 24)),
  _ => null,
};

/// Shows [document], then lets the row go, as a lazy list scrolls it away.
Future<void> _showAndLeave(
  WidgetTester tester,
  PreparedDocument document, {
  void Function(String href)? onLinkTap,
}) async {
  await tester.pumpWidget(
    _host(
      HtmlDocumentView.prepared(
        document,
        slotBuilder: _slots,
        onLinkTap: onLinkTap,
      ),
    ),
  );
  await tester.pump(RenderHtmlDocument.settleTime);
  await tester.pumpWidget(_host(const SizedBox()));
}

PreparedDocument _prepared() => PreparedDocument(
  text: _reply,
  format: const MarkdownFormat(),
  styleSheet: 'p { margin: 0 } pre { margin: 0 }',
  textStyle: _textStyle,
);

void main() {
  testWidgets('a document shown again at the same width is drawn as it was, '
      'nothing made or laid out', (tester) async {
    final document = _prepared();
    addTearDown(document.dispose);
    await _showAndLeave(tester, document);
    final made = document.source.generation;
    final before = document.source.rest;
    expect(before, isNotNull);
    final size = before?.size;
    final text = before?.shownText;

    final tapped = <String>[];
    await tester.pumpWidget(
      _host(
        HtmlDocumentView.prepared(
          document,
          slotBuilder: _slots,
          onLinkTap: tapped.add,
        ),
      ),
    );
    final render = _render(tester);
    expect(document.source.generation, made);
    expect(document.isPrepared, isFalse);
    expect(render.bandsRecorded, 0);
    expect(render.size, size);
    expect(render.shownText, text);
    expect(find.byKey(const ValueKey('code\n')), findsOneWidget);
    expect(document.source.rest, isNull);

    // Its links answer from what was kept.
    final topLeft = tester.getTopLeft(find.byType(HtmlDocumentView));
    final link = render.source.isLoaded;
    expect(link, isFalse);
    await tester.tapAt(topLeft + const Offset(100, 5));
    expect(tapped, ['#three']);
  });

  testWidgets('a document shown again is drawn the same', (tester) async {
    final document = _prepared();
    addTearDown(document.dispose);
    await tester.pumpWidget(
      _host(
        RepaintBoundary(
          child: HtmlDocumentView.prepared(document, slotBuilder: _slots),
        ),
      ),
    );
    final first = await _pixels(tester);
    await tester.pump(RenderHtmlDocument.settleTime);
    await tester.pumpWidget(_host(const SizedBox()));
    await tester.pumpWidget(
      _host(
        RepaintBoundary(
          child: HtmlDocumentView.prepared(document, slotBuilder: _slots),
        ),
      ),
    );
    expect(_render(tester).bandsRecorded, 0);
    expect(await _pixels(tester), first);
  });

  testWidgets('a document shown again at another width is laid out again', (
    tester,
  ) async {
    final document = _prepared();
    addTearDown(document.dispose);
    await _showAndLeave(tester, document);
    final made = document.source.generation;

    await tester.pumpWidget(
      _host(
        HtmlDocumentView.prepared(document, slotBuilder: _slots),
        width: 200,
      ),
    );
    expect(document.source.generation, greaterThan(made));
    expect(_render(tester).bandsRecorded, greaterThan(0));
    expect(_render(tester).size.width, 200);
  });

  testWidgets('what was kept goes when the text, the style or the fonts '
      'change', (tester) async {
    final document = _prepared();
    addTearDown(document.dispose);
    await _showAndLeave(tester, document);
    document.update('$_reply\n\nfive');
    expect(document.source.rest, isNull);
    await tester.pumpWidget(
      _host(HtmlDocumentView.prepared(document, slotBuilder: _slots)),
    );
    expect(_render(tester).shownText, contains('five'));
    expect(_render(tester).bandsRecorded, greaterThan(0));

    await tester.pump(RenderHtmlDocument.settleTime);
    await tester.pumpWidget(_host(const SizedBox()));
    expect(document.source.rest, isNotNull);
    document.setStyle(styleSheet: 'p { margin: 4px 0 }');
    expect(document.source.rest, isNull);

    await _showAndLeave(tester, document);
    expect(document.source.rest, isNotNull);
    await PaintingBinding.instance.handleSystemMessage(const {
      'type': 'fontsChange',
    });
    await tester.pumpWidget(
      _host(HtmlDocumentView.prepared(document, slotBuilder: _slots)),
    );
    expect(_render(tester).bandsRecorded, greaterThan(0));
  });

  testWidgets('a widget of another size lays the document out again', (
    tester,
  ) async {
    final document = _prepared();
    addTearDown(document.dispose);
    await _showAndLeave(tester, document);
    HtmlSlot? taller(HtmlSlotElement element) => switch (element.tag) {
      'pre' => const HtmlSlot.block(SizedBox(height: 50)),
      _ => null,
    };
    await tester.pumpWidget(
      _host(HtmlDocumentView.prepared(document, slotBuilder: taller)),
    );
    expect(_render(tester).bandsRecorded, greaterThan(0));
  });

  testWidgets('text shown again is selected and copied as before', (
    tester,
  ) async {
    final copied = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final document = _prepared();
    addTearDown(document.dispose);
    final shown = ValueNotifier(true);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(800, 600)),
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (context) => SelectableRegion(
                  selectionControls: emptyTextSelectionControls,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 400,
                      child: ValueListenableBuilder(
                        valueListenable: shown,
                        builder: (context, show, _) => switch (show) {
                          true => HtmlDocumentView.prepared(
                            document,
                            slotBuilder: _slots,
                          ),
                          false => const SizedBox(),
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
    Future<String> copy() async {
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      Actions.invoke(
        tester.element(find.byType(HtmlDocumentView)),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .clearSelection();
      await tester.pump();
      return copied.removeLast();
    }

    final before = await copy();
    expect(before, contains('one two three'));
    await tester.pump(RenderHtmlDocument.settleTime);
    shown.value = false;
    await tester.pump();
    shown.value = true;
    await tester.pump();
    expect(_render(tester).bandsRecorded, 0);
    expect(await copy(), before);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a view of its own markup gives back its pictures', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const HtmlDocumentView(html: '<p>own</p>')));
    final source = _render(tester).source;
    await tester.pumpWidget(_host(const SizedBox()));
    expect(source.rest, isNull);
  });
}

Future<List<int>> _pixels(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).last,
  );
  final image = await tester.runAsync(() => boundary.toImage());
  final bytes = await tester.runAsync(() async => image?.toByteData());
  image?.dispose();
  return bytes?.buffer.asUint8List().toList() ?? const [];
}
