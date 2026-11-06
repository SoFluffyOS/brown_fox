import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A page recorded whole, as a document view records it, reaches every
/// paragraph once; those its layout left in the pool must still be there
/// when the recording reaches them, not pushed out by the ones rebuilt
/// before them.
void main() {
  ui.Paragraph paragraph() =>
      (ui.ParagraphBuilder(ui.ParagraphStyle())..addText('x')).build()
        ..layout(const ui.ParagraphConstraints(width: 100));

  test('a pass over more paragraphs than the pool holds finds those it '
      'held', () {
    final pool = ParagraphPool(capacity: 16);
    // Laid out in order, the pool keeps the last sixteen.
    for (var key = 0; key < 32; key++) {
      pool.put(key, paragraph());
    }
    var rebuilt = 0;
    pool.pass(() {
      for (var key = 0; key < 32; key++) {
        if (pool[key] != null) continue;
        rebuilt++;
        pool.put(key, paragraph());
        expect(pool.length, lessThanOrEqualTo(16));
      }
    });
    // The first sixteen are rebuilt, taking turns in a few slots, and the
    // others found but for those the turns took.
    expect(rebuilt, 16 + ParagraphPool.passSlots);
    // Once the pass is over the pool evicts as before.
    for (var key = 100; key < 140; key++) {
      pool.put(key, paragraph());
    }
    expect(pool.length, 16);
    pool.clear();
  });

  test('a page recorded whole finds the paragraphs the pool held', () {
    final rows = [
      for (var row = 0; row < 600; row++)
        '<p>row $row <span style="background:#ccc">$row</span> end</p>',
    ].join();
    final document = layoutHtml(rows, css: 'p { margin: 0 }');
    final inline = document.layout.inline;
    int record({required bool passed}) {
      final before = inline.paragraphsBuilt;
      final recorder = ui.PictureRecorder();
      void paint() => HtmlPainter(document).paint(
        ui.Canvas(recorder),
        ui.Rect.fromLTWH(0, 0, 400, document.layout.documentHeight),
      );
      switch (passed) {
        case true:
          document.layout.paragraphs.pass(paint);
        case false:
          paint();
      }
      recorder.endRecording().dispose();
      return inline.paragraphsBuilt - before;
    }

    // Each paragraph rebuilt evicts the next one the recording reaches.
    expect(record(passed: false), 600);
    expect(record(passed: false), 600);
    expect(record(passed: true), 600 - 256 + ParagraphPool.passSlots);
    expect(document.layout.paragraphs.length, lessThanOrEqualTo(256));
  });

  testWidgets(
    'a document view finds the paragraphs it kept when it records its page',
    (
      tester,
    ) async {
      // Inline boxes with backgrounds draw from the live paragraph.
      final rows = [
        for (var row = 0; row < 600; row++)
          '<p>row $row <span style="background:#ccc">$row</span> end</p>',
      ].join();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(800, 600)),
            child: DefaultTextStyle(
              style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  child: SingleChildScrollView(
                    child: HtmlDocumentView(
                      html: rows,
                      styleSheet: 'p { margin: 0 }',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      );
      // Layout leaves the last paragraphs in the pool; the recording builds
      // only the others again.
      expect(
        render.document.layout.inline.paragraphsBuilt,
        600 - 256 + ParagraphPool.passSlots,
      );
    },
  );
}
