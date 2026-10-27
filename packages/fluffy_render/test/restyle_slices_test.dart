import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a restyle of the page on screen runs over several frames, and '
      'the page keeps its layout until it is done', (tester) async {
    final rows = [
      for (var index = 0; index < 600; index++)
        '<p class="row" id="r$index" style="margin:0">row $index</p>',
    ].join();
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    document.extraSheets.add(
      'html { font-size: 10px } body { margin: 0 } .row { height: 20px }',
    );
    document.loadString(rows);
    document.restyleSlice = Duration.zero;
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: HtmlView(document: document, controller: controller),
          ),
        ),
      ),
    );
    expect(document.boxOf('r3').y, 60);
    // A page that does not move restyles in one frame.
    document.extraSheets.add('.row { height: 25px }');
    document.reloadStyles();
    document.notifyChanged();
    await tester.pump();
    expect(document.restyleLeft, isFalse);
    expect(document.boxOf('r3').y, 75);
    // While it scrolls, a restyle is cut over frames.
    controller.scrollTo(10);
    await tester.pump();
    document.extraSheets.add('.row { height: 30px }');
    document.reloadStyles();
    document.notifyChanged();
    await tester.pump();
    expect(document.restyleLeft, isTrue);
    expect(document.boxOf('r3').y, 75);
    var frames = 1;
    while (document.restyleLeft && frames < 2000) {
      await tester.pump();
      frames++;
    }
    expect(frames, greaterThan(2));
    expect(document.restyleLeft, isFalse);
    expect(document.boxOf('r3').y, 90);
  });
}
