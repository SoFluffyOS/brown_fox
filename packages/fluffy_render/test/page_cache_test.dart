import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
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

    test('strips replayed while scrolling match a direct paint', () async {
      final doc = layoutHtml(_page, css: 'body { margin: 0 }', height: 100);
      doc.pump(100, 100);
      final tiles = PageTiles();
      final painter = HtmlPainter(doc, showScrollbars: false);
      for (final scrollY in [0.0, 30.0, 75.0, 130.0, 170.0, 400.0, 360.0]) {
        final visible = ui.Rect.fromLTWH(0, scrollY, 100, 100);
        final direct = await _bytes(
          (canvas) {
            canvas.translate(0, -scrollY);
            HtmlPainter(doc, showScrollbars: false).paint(canvas, visible);
          },
          100,
          100,
        );
        final replayed = await _bytes(
          (canvas) {
            canvas.translate(0, -scrollY);
            tiles.paint(
              canvas,
              visible,
              painter: painter,
              changes: doc.changeCount,
              zoom: 1,
            );
          },
          100,
          100,
        );
        expect(replayed, direct, reason: 'scroll $scrollY');
      }
      expect(tiles.stripCount, greaterThan(1));
      // The sticky box was recorded once and moved to where it sticks.
      expect(painter.movingReplays, greaterThan(3));
      tiles.dispose();
    });

    test('a sticky box is painted, not recorded, while the page changes '
        'from frame to frame, and recorded once it stays', () async {
      final doc = layoutHtml(_page, css: 'body { margin: 0 }', height: 100);
      doc.pump(100, 100);
      final painter = HtmlPainter(doc, showScrollbars: false);
      const visible = ui.Rect.fromLTWH(0, 30, 100, 100);
      void frame(Object state) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        painter
          ..paintLayers(visible).dispose()
          ..paintMoving(canvas, visible, recordingsFor: state);
        recorder.endRecording().dispose();
      }

      for (var state = 0; state < 6; state++) {
        frame(state);
      }
      expect(painter.movingReplays, 0);
      for (var repeat = 0; repeat < 6; repeat++) {
        frame('still');
      }
      expect(painter.movingReplays, 6 - HtmlPainter.framesBeforeRecording);
      painter.dispose();
    });

    test('a sticky box keeps its recording while the page changes outside '
        'it, and is recorded again once it changes inside', () async {
      final doc = layoutHtml(
        '<div id="side" style="position:sticky;top:0;height:40px;z-index:1">'
        '<a id="in" style="display:block;height:20px">in</a></div>'
        '<div id="out" style="height:900px">out</div>',
        css: 'body { margin: 0 } .on { background: #0a0 }',
        height: 100,
      );
      doc.pump(100, 100);
      final tiles = PageTiles();
      final painter = HtmlPainter(doc, showScrollbars: false);
      var scrollY = 0.0;
      Future<Uint8List> frame(HtmlPainter by, {bool direct = false}) {
        scrollY += 10;
        final visible = ui.Rect.fromLTWH(0, scrollY, 100, 100);
        return _bytes(
          (canvas) {
            canvas.translate(0, -scrollY);
            if (direct) {
              by.paint(canvas, visible);
              return;
            }
            tiles.paint(
              canvas,
              visible,
              painter: by,
              changes: doc.changeCount,
              zoom: 1,
            );
          },
          100,
          100,
        );
      }

      void toggle(String id, bool on) {
        doc.arena.setAttribute(doc.byId(id), Atoms.classAttr, switch (on) {
          true => 'on',
          false => '',
        });
        doc.pump(100, 100);
        doc.notifyChanged();
      }

      for (var settle = 0; settle < 5; settle++) {
        await frame(painter);
      }
      expect(painter.movingRecordings, 1);
      final replaysBefore = painter.movingReplays;
      for (var change = 0; change < 6; change++) {
        toggle('out', change.isEven);
        await frame(painter);
      }
      // Changes outside the sticky box keep its recording.
      expect(painter.movingReplays - replaysBefore, 6);
      expect(painter.movingRecordings, 1);
      toggle('in', true);
      for (var settle = 0; settle < 5; settle++) {
        await frame(painter);
      }
      expect(painter.movingRecordings, 2);
      scrollY -= 10;
      final replayed = await frame(painter);
      scrollY -= 10;
      final direct = await frame(
        HtmlPainter(doc, showScrollbars: false),
        direct: true,
      );
      expect(replayed, direct);
      tiles.dispose();
      painter.dispose();
    });

    test('a change inside a sticky box keeps the recording of the rest of '
        'the view, and a change outside it does not', () async {
      final doc = layoutHtml(
        '<div id="side" style="position:sticky;top:0;height:40px;z-index:1">'
        '<a id="in" style="display:block;height:20px">in</a></div>'
        '<div id="out" style="height:900px">out</div>',
        css: 'body { margin: 0 } .on { background: #0a0 }',
        height: 100,
      );
      doc.pump(100, 100);
      final tiles = PageTiles();
      final painter = HtmlPainter(doc, showScrollbars: false);
      const visible = ui.Rect.fromLTWH(0, 50, 100, 100);
      Future<Uint8List> frame(HtmlPainter by, {bool direct = false}) => _bytes(
        (canvas) {
          canvas.translate(0, -visible.top);
          if (direct) {
            by.paint(canvas, visible);
            return;
          }
          tiles.paint(
            canvas,
            visible,
            painter: by,
            changes: doc.changeCount,
            zoom: 1,
          );
        },
        100,
        100,
      );

      void toggle(String id, bool on) {
        doc.arena.setAttribute(doc.byId(id), Atoms.classAttr, switch (on) {
          true => 'on',
          false => '',
        });
        doc.pump(100, 100);
        tiles.relaidOut();
        doc.notifyChanged();
      }

      for (var settle = 0; settle < 5; settle++) {
        await frame(painter);
      }
      final recorded = tiles.recorded;
      for (var change = 0; change < 4; change++) {
        toggle('in', change.isEven);
        final replayed = await frame(painter);
        final direct = await frame(
          HtmlPainter(doc, showScrollbars: false),
          direct: true,
        );
        expect(replayed, direct, reason: 'change $change');
      }
      expect(tiles.recorded, recorded);
      toggle('out', true);
      final replayed = await frame(painter);
      final direct = await frame(
        HtmlPainter(doc, showScrollbars: false),
        direct: true,
      );
      expect(replayed, direct);
      expect(tiles.recorded, recorded + 1);
      tiles.dispose();
      painter.dispose();
    });

    test('nothing past what layout reached is kept', () async {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      doc.extraSheets.add(
        'html { font-size: 10px } body { margin: 0 } p { margin: 0 }',
      );
      doc.loadString(
        [
          for (var row = 0; row < 200; row++)
            '<p style="background:#${switch (row.isEven) {
              true => 'f00',
              false => '00f',
            }}">row $row has words</p>',
        ].join(),
      );
      doc.pump(100, 100, visibleBottom: 100);
      expect(doc.layout.deferral.isComplete, isFalse);
      final tiles = PageTiles();
      final painter = HtmlPainter(doc, showScrollbars: false);
      final recorder = ui.PictureRecorder();
      final scratch = ui.Canvas(recorder);
      for (final top in [0.0, 100.0]) {
        tiles.paint(
          scratch,
          ui.Rect.fromLTWH(0, top, 100, 100),
          painter: painter,
          changes: doc.changeCount,
          zoom: 1,
          laidOutTo: doc.layout.deferral.laidOutTo,
        );
      }
      recorder.endRecording().dispose();
      // Layout ahead of the view fills in the rest without a change.
      doc.pump(100, 100);
      const visible = ui.Rect.fromLTWH(0, 200, 100, 100);
      final direct = await _bytes(
        (canvas) {
          canvas.translate(0, -200);
          HtmlPainter(doc, showScrollbars: false).paint(canvas, visible);
        },
        100,
        100,
      );
      final replayed = await _bytes(
        (canvas) {
          canvas.translate(0, -200);
          tiles.paint(
            canvas,
            visible,
            painter: painter,
            changes: doc.changeCount,
            zoom: 1,
            laidOutTo: doc.layout.deferral.laidOutTo,
          );
        },
        100,
        100,
      );
      expect(replayed, direct);
      tiles.dispose();
    });

    test('strips stay under their byte budget', () {
      final rows = [
        for (var i = 0; i < 400; i++) '<p>row $i with some words</p>',
      ].join();
      final doc = layoutHtml(rows, css: 'body { margin: 0 }', height: 100);
      doc.pump(200, 100);
      final tiles = PageTiles(maxBytes: 64 * 1024);
      final painter = HtmlPainter(doc, showScrollbars: false);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      for (var top = 0.0; top < 6000; top += 60) {
        tiles.paint(
          canvas,
          ui.Rect.fromLTWH(0, top, 200, 100),
          painter: painter,
          changes: doc.changeCount,
          zoom: 1,
        );
      }
      recorder.endRecording().dispose();
      expect(tiles.bytes, lessThanOrEqualTo(64 * 1024 + 32 * 1024));
      tiles.dispose();
      expect(tiles.bytes, 0);
    });

    test(
      'a fixed box inside a translucent box keeps the page tied to its offset',
      () {
        // A transform would hold the fixed box, which then scrolls with the
        // page; opacity does not.
        final doc = layoutHtml(
          '<div style="opacity:0.5"><div style="position:fixed;'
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

    testWidgets('a scroll step records about one step of the page', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      expect(view.pagesRecorded, 1);
      controller.scrollTo(30);
      await tester.pump();
      final first = view.recordedHeight;
      for (var step = 2; step <= 20; step++) {
        controller.scrollTo(step * 30.0);
        await tester.pump();
      }
      // Nineteen steps of 30 pixels, and the step kept ahead of the view.
      expect(view.recordedHeight - first, lessThan(19 * 30 + 60));
      expect(view.recordedHeight - first, greaterThanOrEqualTo(19 * 30));
    });

    testWidgets('scrolling back over what was shown records nothing', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      for (final y in [20.0, 40.0, 60.0, 80.0]) {
        controller.scrollTo(y);
        await tester.pump();
      }
      final before = view.pagesRecorded;
      for (final y in [60.0, 45.0, 60.0, 75.0]) {
        controller.scrollTo(y);
        await tester.pump();
      }
      expect(view.pagesRecorded, before);
    });

    testWidgets('a jump past the recording starts over at the new place', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      controller.scrollTo(20);
      await tester.pump();
      final before = view.recordedHeight;
      controller.scrollTo(2000);
      await tester.pump();
      // The view and nothing ahead: a step that long jumps past it anyway.
      expect(view.recordedHeight - before, 100);
    });

    testWidgets('time between frames records the page the scroll moves to', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      controller.scrollTo(30);
      await tester.pump();
      // Between frames: up to one view past the edge it moves towards.
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      final before = view.pagesRecorded;
      final height = view.recordedHeight;
      expect(height, lessThanOrEqualTo(100 + 130 + 100));
      for (final y in [60.0, 90.0]) {
        controller.scrollTo(y);
        await tester.pump();
      }
      // The frames of the scroll replayed what was recorded before them.
      expect(view.pagesRecorded, before);
      expect(view.recordedHeight, height);
    });

    testWidgets('a page standing still records nothing ahead', (
      tester,
    ) async {
      final doc = make();
      final controller = HtmlViewportController();
      final view = await mount(tester, doc, controller);
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      expect(view.pagesRecorded, 1);
      expect(view.recordedHeight, 100);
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
