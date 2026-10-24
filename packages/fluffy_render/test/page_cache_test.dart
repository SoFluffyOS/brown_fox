import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _page =
    '<div style="position:sticky;top:10px;z-index:1;height:20px;background:#00f"></div>'
    '<div style="position:fixed;top:60px;left:0;width:40px;height:30px;'
    'background:#0a0"></div>'
    '<div style="height:900px;background:linear-gradient(#f00,#ff0)"></div>'
    '<p>trailing words</p>';

Future<Uint8List> _bytes(
  void Function(ui.Canvas canvas) paint,
  int width,
  int height,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  paint(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data?.buffer.asUint8List() ?? Uint8List(0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a recorded page', () {
    test(
      'replayed with the fixed and sticky boxes it matches a direct paint',
      () async {
        final doc = layoutHtml(_page, css: 'body { margin: 0 }', height: 100);
        doc.pump(100, 100);
        for (final scrollY in [0.0, 130.0, 400.0]) {
          final visible = ui.Rect.fromLTWH(0, scrollY, 100, 100);
          final direct = await _bytes(
            (canvas) {
              canvas.translate(0, -scrollY);
              HtmlPainter(doc, showScrollbars: false).paint(canvas, visible);
            },
            100,
            100,
          );
          final painter = HtmlPainter(doc, showScrollbars: false);
          final recorder = ui.PictureRecorder();
          painter.paintPage(
            ui.Canvas(recorder),
            ui.Rect.fromLTRB(0, scrollY - 50, 100, scrollY + 150),
          );
          final page = recorder.endRecording();
          expect(painter.pageIsScrollFree, isTrue);
          expect(painter.hasMovingBoxes, isTrue);
          final replayed = await _bytes(
            (canvas) {
              canvas.translate(0, -scrollY);
              canvas.drawPicture(page);
              painter.paintMoving(canvas, visible);
            },
            100,
            100,
          );
          page.dispose();
          expect(replayed, direct, reason: 'scroll $scrollY');
        }
      },
    );

    test(
      'a fixed box inside a transform keeps the page tied to its offset',
      () {
        final doc = layoutHtml(
          '<div style="transform:translateX(5px)"><div style="position:fixed;'
          'top:0;width:10px;height:10px"></div></div>',
          css: 'body { margin: 0 }',
          height: 100,
        );
        final painter = HtmlPainter(doc, showScrollbars: false);
        final recorder = ui.PictureRecorder();
        painter.paintPage(
          ui.Canvas(recorder),
          const ui.Rect.fromLTWH(0, 0, 400, 100),
        );
        recorder.endRecording().dispose();
        expect(painter.pageIsScrollFree, isFalse);
      },
    );
  });

  group('the viewport', () {
    FluffyDocument make() {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      doc.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      doc.loadString(
        '<div style="height:3000px;background:linear-gradient(#f00,#00f)"></div>',
      );
      return doc;
    }

    Future<RenderHtmlViewport> mount(
      WidgetTester tester,
      FluffyDocument doc,
      HtmlViewportController controller,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              height: 100,
              child: HtmlView(document: doc, controller: controller),
            ),
          ),
        ),
      );
      return tester.allRenderObjects.whereType<RenderHtmlViewport>().first;
    }

    testWidgets('scrolling inside the recording does not paint again', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      expect(view.pagesRecorded, 1);
      controller.scrollTo(20);
      await tester.pump();
      expect(view.pagesRecorded, 2);
      for (final y in [25.0, 40.0, 60.0, 10.0]) {
        controller.scrollTo(y);
        await tester.pump();
      }
      expect(view.pagesRecorded, 2);
      controller.scrollTo(400);
      await tester.pump();
      expect(view.pagesRecorded, 3);
    });

    testWidgets('a change to the document records the page again', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      controller.scrollTo(20);
      await tester.pump();
      final before = view.pagesRecorded;
      doc.notifyChanged();
      await tester.pump();
      expect(view.pagesRecorded, before + 1);
    });

    testWidgets('an idle clock tick does not record the page again', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      controller.scrollTo(20);
      await tester.pump();
      final before = view.pagesRecorded;
      doc.notifyTick();
      await tester.pump();
      expect(view.pagesRecorded, before);
      doc.liveContent = true;
      doc.notifyTick();
      await tester.pump();
      expect(view.pagesRecorded, before + 1);
    });
  });
}
