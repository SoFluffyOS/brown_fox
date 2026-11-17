import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style =
    'body { margin: 0 } '
    '.wide { display: block; width: max-content; max-width: 100%; '
    'overflow-x: auto; font-size: 10px }';

String _cells(int count) =>
    [for (var index = 0; index < count; index++) '<td>cell$index</td>'].join();

Future<RenderHtmlDocument> _pump(
  WidgetTester tester, {
  ScrollController? outer,
  Widget Function(Widget page)? around,
}) async {
  final page = HtmlDocumentView(
    html:
        '<p>above</p><table class="wide"><tr>${_cells(40)}</tr></table>'
        '<p>below</p>',
    styleSheet: _style,
  );
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(400, 600)),
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: SingleChildScrollView(
                controller: outer,
                child: switch (around) {
                  final wrap? => wrap(page),
                  null => page,
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return tester.renderObject<RenderHtmlDocument>(
    find.byType(HtmlDocumentView),
  );
}

Offset _tableAt(RenderHtmlDocument render) {
  for (var y = 0.0; y < 100; y += 2) {
    if (render.scrollerAcrossAt(Offset(20, y)) != null) {
      return render.localToGlobal(Offset(20, y));
    }
  }
  fail('no table that scrolls across');
}

double _scrollOf(RenderHtmlDocument render) {
  final node = render.scrollerAcrossAt(render.globalToLocal(_tableAt(render)));
  return switch (node) {
    final node? => render.document.layout.scrollOf(node).dx,
    null => 0,
  };
}

void main() {
  testWidgets('a wheel turned across over a table too wide for the page '
      'scrolls the table, not the page', (tester) async {
    final render = await _pump(tester);
    final at = _tableAt(render);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(60, 0)));
    await tester.pump();

    expect(_scrollOf(render), 60);
  });

  testWidgets('the table draws again where it scrolled to', (tester) async {
    final render = await _pump(tester);
    final at = _tableAt(render);
    await tester.pump();
    final recorded = render.bandsRecorded;

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(60, 0)));
    await tester.pump();

    expect(render.bandsRecorded, greaterThan(recorded));
  });

  testWidgets('what the table shows moves with its scroll', (tester) async {
    final render = await _pump(
      tester,
      around: (page) => RepaintBoundary(child: page),
    );
    final at = _tableAt(render);
    Future<List<int>> pixels() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).last,
      );
      final image = await tester.runAsync(() async {
        final image = boundary.toImageSync();
        final bytes = await image.toByteData();
        image.dispose();
        return bytes;
      });
      return image?.buffer.asUint8List().toList() ?? const [];
    }

    final before = await pixels();
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(200, 0)));
    await tester.pump();
    final after = await pixels();

    expect(before, isNotEmpty);
    expect(after, isNot(equals(before)));
  });

  testWidgets('the table keeps its scroll when the view lets its page go '
      'at rest and makes it again', (tester) async {
    final render = await _pump(tester);
    final at = _tableAt(render);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(60, 0)));
    await tester.pump();
    await tester.pump(RenderHtmlDocument.settleTime);
    expect(render.source.isLoaded, isFalse, reason: 'let go at rest');

    expect(_scrollOf(render), 60);
  });

  testWidgets('a wheel turned down over the table scrolls the page', (
    tester,
  ) async {
    final outer = ScrollController();
    addTearDown(outer.dispose);
    final render = await _pump(tester, outer: outer);
    final at = _tableAt(render);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
    await tester.pump();

    expect(_scrollOf(render), 0);
  });

  testWidgets('a wheel turned with Shift held scrolls the table across', (
    tester,
  ) async {
    final render = await _pump(tester);
    final at = _tableAt(render);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 50)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(_scrollOf(render), 50);
  });

  testWidgets('a trackpad swipe across scrolls the table', (tester) async {
    final render = await _pump(tester);
    final at = _tableAt(render);

    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(-30, 0)),
    );
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(-90, 0)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());
    await tester.pump();

    expect(_scrollOf(render), greaterThan(0));
  });

  testWidgets('after scrolling, a drag selects the text drawn under it', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 600)),
          child: DefaultTextStyle(
            style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
            child: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (context) => SelectableRegion(
                    selectionControls: emptyTextSelectionControls,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: 400,
                        child: HtmlDocumentView(
                          html:
                              '<table class="wide"><tr>${_cells(40)}</tr></table>',
                          styleSheet: _style,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final render = tester.renderObject<RenderHtmlDocument>(
      find.byType(HtmlDocumentView),
    );
    final node = render.scrollerAcrossAt(const Offset(4, 8));
    expect(node, isNotNull);
    expect(render.scrollAcross(node ?? 0, 1000), isTrue);
    await tester.pump();

    final gesture = await tester.startGesture(
      const Offset(4, 8),
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(gesture.removePointer);
    await tester.pump();
    await gesture.moveTo(const Offset(150, 8));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    Actions.invoke(
      tester.element(find.byType(HtmlDocumentView)),
      CopySelectionTextIntent.copy,
    );
    await tester.pump();

    expect(copied.single, isNot(contains('cell0')));
    expect(copied.single, contains('cell18'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
