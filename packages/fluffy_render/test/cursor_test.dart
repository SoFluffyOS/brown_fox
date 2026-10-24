import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the cursor keyword under the pointer', () {
    final doc = layoutHtml(
      '<p style="margin:0;height:20px;font-size:10px">words</p>'
      '<a href="/x" style="display:block;height:20px;font-size:10px">link</a>'
      '<div style="height:20px;cursor:ns-resize"></div>'
      '<p style="margin:0;height:20px;font-size:10px;user-select:none">'
      'fixed</p>',
    );
    final controller = InteractionController(doc);

    test('is the text cursor over text, the arrow beside it', () {
      expect(controller.pointerMove(5, 5, 0), Kw.text);
      expect(controller.pointerMove(150, 5, 0), Kw.auto);
    });

    test('follows CSS on links and resize handles', () {
      expect(controller.pointerMove(5, 25, 0), Kw.pointer);
      expect(controller.pointerMove(5, 45, 0), Kw.nsResize);
    });

    test('stays the arrow over text that cannot be selected', () {
      expect(controller.pointerMove(5, 65, 0), Kw.auto);
    });
  });

  testWidgets('the view shows the cursor CSS asks for', (tester) async {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    document.loadString(
      '<p style="margin:0;height:20px">words</p>'
      '<div style="height:20px;cursor:grabbing"></div>',
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 300,
          height: 100,
          child: HtmlView(document: document),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await mouse.moveTo(const Offset(6, 5));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.text,
    );
    await mouse.moveTo(const Offset(6, 25));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.grabbing,
    );
    await mouse.removePointer();
  });
}
