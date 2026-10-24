import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument laidOut(String html, {double width = 400}) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add(
    'html { font-size: 10px } body { margin: 0 } p { margin: 0 }',
  );
  document.loadString(html);
  document.pump(width, 300);
  return document;
}

void main() {
  testWidgets('finds each occurrence with the rectangle it is drawn in', (
    tester,
  ) async {
    final document = laidOut('<p>hello world hello</p>');
    final matches = TextFinder(document).find('hello');
    expect(matches, hasLength(2));
    // Ahem draws every glyph as a 10px square.
    expect(matches[0].rects.single.left, 0);
    expect(matches[0].rects.single.width, closeTo(50, 0.01));
    expect(matches[1].rects.single.left, closeTo(120, 0.01));
    expect(matches[0].rects.single.height, 10);
  });

  testWidgets('is case-insensitive and reads text as shown', (tester) async {
    final document = laidOut(
      '<p>Fox  and\n  FOX</p><p style="text-transform:uppercase">fox</p>',
    );
    final matches = TextFinder(document).find('fOx');
    expect(matches, hasLength(3));
    expect(matches.map((m) => m.rects.first.top), [0, 0, 10]);
    expect(TextFinder(document).find('fox and fox'), hasLength(1));
  });

  testWidgets('matches across inline elements and reports each line', (
    tester,
  ) async {
    final document = laidOut(
      '<p>one <b>two</b> three four five six</p>',
      width: 100,
    );
    expect(TextFinder(document).find('one two'), hasLength(1));
    // "three four five six" does not fit one 10-character line.
    final wrapped = TextFinder(document).find('four five');
    expect(wrapped, hasLength(1));
  });

  testWidgets('hidden text and blank queries find nothing', (tester) async {
    final document = laidOut(
      '<p>visible</p><div style="display:none"><p>secret visible</p></div>',
    );
    expect(TextFinder(document).find('visible'), hasLength(1));
    expect(TextFinder(document).find('secret'), isEmpty);
    expect(TextFinder(document).find('   '), isEmpty);
    expect(TextFinder(document).find(''), isEmpty);
  });

  testWidgets('results come in reading order and respect the limit', (
    tester,
  ) async {
    final document = laidOut('<p>a</p><p>b a</p><p>a</p>');
    final matches = TextFinder(document).find('a');
    expect(matches.map((m) => m.rects.first.top), [0, 10, 20]);
    expect(TextFinder(document).find('a', limit: 2), hasLength(2));
  });

  testWidgets('positions include the box the text sits in', (tester) async {
    final document = laidOut(
      '<div style="margin-left:30px;padding-top:7px"><p>xx target</p></div>',
    );
    final match = TextFinder(document).find('target').single;
    expect(match.bounds.left, closeTo(60, 0.01));
    expect(match.bounds.top, 7);
  });

  test(
    'highlights track focus and ask for a refresh when the layout moves',
    () {
      final highlights = FindHighlights();
      var stale = 0;
      highlights.onStale = () => stale++;
      var changes = 0;
      highlights.addListener(() => changes++);
      final matches = [
        FindMatch([const ui.Rect.fromLTWH(0, 0, 10, 10)]),
        FindMatch([const ui.Rect.fromLTWH(0, 20, 10, 10)]),
      ];
      highlights.show(matches, 1, layout: (400, 1));
      expect(highlights.current, 1);
      expect(highlights.currentBounds, const ui.Rect.fromLTWH(0, 20, 10, 10));
      highlights.layoutChanged((400, 1));
      expect(stale, 0);
      highlights.layoutChanged((200, 1));
      expect(stale, 1);
      highlights.focus(0);
      expect(highlights.current, 0);
      highlights.clear();
      expect(highlights.matches, isEmpty);
      expect(highlights.current, -1);
      expect(changes, 3);
      highlights.layoutChanged((100, 2));
      expect(stale, 1);
    },
  );
}
