import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Each draw of a native paragraph walks all its lines, so a paragraph whose
/// lines are drawn one by one costs the square of its lines. Lines that draw
/// nothing and lines that move alike must not each cost a draw.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a paragraph of inline blocks and spaces alone draws nothing', () async {
    // A 14px/1.4 line is 19.6px, so its baselines fall within pixels and
    // each line would be drawn on its own.
    final cards = List.filled(
      120,
      '<span style="display:inline-block;width:90px;height:7px;'
      'background:#00f"></span> ',
    ).join();
    final document = layoutHtml(
      '<!DOCTYPE html><div style="margin:0;font:14px/1.4 Ahem;width:200px">'
      '$cards</div>',
      width: 200,
      height: 400,
    );
    LaidParagraph.draws = 0;
    final pixels = await renderPixels(document, width: 200, height: 400);
    expect(LaidParagraph.draws, 0);
    // The blocks themselves are painted.
    expect(pixels.inkIn(0, 0, 200, 40), greaterThan(0));
  });

  test('lines of text between lines of inline blocks are drawn once '
      'each at most', () async {
    final rows = List.filled(
      30,
      'aa<br><span style="display:inline-block;width:10px;height:7px">'
      '</span><br>',
    ).join();
    final document = layoutHtml(
      '<!DOCTYPE html><div style="margin:0;font:10px/1.37 Ahem;width:100px">'
      '${rows}bb</div>',
      width: 100,
      height: 1000,
    );
    LaidParagraph.draws = 0;
    final pixels = await renderPixels(document, width: 100, height: 1000);
    expect(LaidParagraph.draws, inInclusiveRange(1, 31));
    // The first line's text and the last one's are drawn.
    expect(pixels.inkIn(0, 0, 20, 14), greaterThan(0));
    final last = (document.layout.documentHeight - 14).floor();
    expect(pixels.inkIn(0, last, 20, last + 14), greaterThan(0));
  });

  test('a sticky line keeps its recorded text while the page scrolls by '
      'fractions of a pixel', () {
    final document = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><div style="height:3000px">'
      '<p style="position:sticky;top:0;margin:0;font:14px/1.4 Ahem">aa</p>'
      '</div></body>',
      width: 200,
      height: 300,
    );
    final painter = HtmlPainter(document);
    LaidParagraph.draws = 0;
    for (final scrollY in [10.25, 20.5, 30.75, 41.1, 52.6]) {
      final visible = ui.Rect.fromLTWH(0, scrollY, 200, 300);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final moving = painter.paintPage(canvas, visible);
      painter.paintMoving(canvas, visible, boxes: moving);
      recorder.endRecording().dispose();
    }
    expect(LaidParagraph.draws, 1);
  });
}
