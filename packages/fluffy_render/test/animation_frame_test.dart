import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(String html, String css) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets
    ..add('html { font-size: 10px } body { margin: 0 }')
    ..add(css);
  document.loadString(html);
  return document;
}

/// Counts how often it paints, to tell a page frame from a window repaint.
final class _CountingBox extends RenderProxyBox {
  var paints = 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    paints++;
    super.paint(context, offset);
  }
}

final class _Counting extends SingleChildRenderObjectWidget {
  const _Counting({required this.box, super.child});

  final _CountingBox box;

  @override
  RenderObject createRenderObject(BuildContext context) => box;
}

void main() {
  const css =
      '@keyframes slide { from { transform: translateX(0px) } '
      'to { transform: translateX(100px) } }'
      '#a { width: 20px; height: 20px; background: #000;'
      ' animation: slide 1s linear infinite }';

  testWidgets('a transform animation frame repaints only the page', (
    tester,
  ) async {
    final document = _document('<div id="a"></div><p>text</p>', css);
    final around = _CountingBox();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: _Counting(
          box: around,
          child: SizedBox(
            width: 200,
            height: 100,
            child: HtmlView(document: document),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final changes = document.changeCount;
    final repaints = document.repaintCount;
    final windowPaints = around.paints;
    final layout = document.layoutMicros;
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(document.repaintCount, greaterThan(repaints));
    expect(document.changeCount, changes);
    expect(document.layoutMicros, layout);
    expect(around.paints, windowPaints);
    final viewport = tester.allRenderObjects
        .whereType<RenderHtmlViewport>()
        .single;
    expect(viewport.isRepaintBoundary, isTrue);
    await tester.pumpWidget(const SizedBox());
    document.dispose();
  });
}
