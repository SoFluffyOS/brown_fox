import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double indentOf(FluffyDocument doc, String id) {
    final run = doc.layout.store.runs[doc.byId(id)]!.first;
    final paragraph = doc.layout.inline.paragraphFor(run);
    final spacers = paragraph.getBoxesForPlaceholders();
    if (spacers.isEmpty) return 0;
    return spacers.first.right - spacers.first.left;
  }

  ui.Paragraph paragraphOf(FluffyDocument doc, String id) {
    final run = doc.layout.store.runs[doc.byId(id)]!.first;
    return doc.layout.inline.paragraphFor(run);
  }

  test('an inside symbol marker takes room before the first line', () {
    final inside = layoutHtml(
      '<ul><li id="a">text</li></ul>',
      css:
          'ul { margin: 0; padding: 0; list-style: disc inside; font: 16px sans-serif }',
    );
    final outside = layoutHtml(
      '<ul><li id="a">text</li></ul>',
      css:
          'ul { margin: 0; padding: 0; list-style: disc outside; font: 16px sans-serif }',
    );
    // An em, a third of the 13px ascent and a pixel, as Chrome measures it.
    expect(indentOf(inside, 'a'), 21);
    expect(indentOf(outside, 'a'), 0);
  });

  test('a summary has its disclosure triangle inside the line', () {
    final doc = layoutHtml(
      '<details open><summary id="s">More</summary><p id="p">body</p></details>',
      css: 'body { margin: 0; font: 16px sans-serif }',
    );
    expect(indentOf(doc, 's'), closeTo(16.96, 0.5));
    expect(indentOf(doc, 'p'), 0);
    final lines = paragraphOf(doc, 's').computeLineMetrics();
    expect(lines.length, 1);
  });
}
