import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 300, height: 200, child: child),
  ),
);

void main() {
  final rows = [
    for (var index = 0; index < 400; index++)
      '<p id="r$index" style="margin:0;height:20px">row $index</p>',
  ].join();

  testWidgets('the view lays out its screen first and the rest as it scrolls', (
    tester,
  ) async {
    final document = _document(rows);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final deferral = document.layout.deferral;
    expect(deferral.isComplete, isFalse);
    expect(deferral.isDeferred(document.byId('r300')), isTrue);
    expect(controller.contentHeight, 8000);
    for (var top = 0.0; top <= 6000; top += 150) {
      controller.scrollTo(top);
      await tester.pump();
      final shown = (top / 20).floor() + 9;
      expect(deferral.isDeferred(document.byId('r$shown')), isFalse);
    }
    expect(deferral.isDeferred(document.byId('r390')), isTrue);
  });

  testWidgets('a jump far down lays out the view it lands on', (tester) async {
    final document = _document(rows);
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    controller.scrollTo(7000);
    await tester.pump();
    final node = document.byId('r355');
    expect(document.layout.deferral.isDeferred(node), isFalse);
    expect(document.layout.borderBoxInDocument(node).top, 7100);
  });
}
