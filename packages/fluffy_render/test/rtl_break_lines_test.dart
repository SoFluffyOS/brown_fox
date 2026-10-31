import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _font = '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf';

final _available = File(_font).existsSync();

FluffyDocument _layout(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'LiberationSans',
      serif: 'LiberationSans',
      monospace: 'LiberationSans',
      installed: const {'liberationsans'},
    ),
  );
  document.extraSheets.add(
    'body { margin: 0; font: 16px sans-serif } div { width: 300px }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// The left and right of every line of every text node in [id], to the
/// nearest pixel.
List<(int, int)> _lines(FluffyDocument doc, String id) {
  final rects = <(int, int)>[];
  for (
    var node = doc.arena.firstChildIdx[doc.byId(id)];
    node >= 0;
    node = doc.arena.nextSiblingIdx[node]
  ) {
    if (doc.arena.isElement(node)) continue;
    for (final rect in ClientRects(
      doc.layout,
    ).textRects(node, 0, doc.arena.textOf(node).length)) {
      if (rect.width > 0) rects.add((rect.left.round(), rect.right.round()));
    }
  }
  return rects;
}

// A line of right-to-left text ended by a forced break stands where its
// alignment puts it, as Chrome has it (line probe page rtlbreaks): the text
// engine shapes the break in the text's font, whose missing glyph moved the
// line's glyphs right of where the line stands by its width.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!_available) return;
    final loader = FontLoader('LiberationSans')
      ..addFont(
        Future.value(ByteData.sublistView(File(_font).readAsBytesSync())),
      );
    await loader.load();
  });

  test('lines of Hebrew ended by <br> end at the right edge', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" dir="rtl">שלום עולם<br>מה<br>שלומך היום</div>',
    );
    final rights = {for (final (_, right) in _lines(doc, 'd')) right};
    expect(rights, {300});
  });

  test('lines of Hebrew ended by <br> start at the left edge', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" dir="rtl" style="text-align:left">שלום עולם<br>מה<br>'
      'שלומך</div>',
    );
    final lefts = {for (final (left, _) in _lines(doc, 'd')) left};
    expect(lefts, {0});
  });

  test('a preserved newline in Hebrew ends its line at the right edge', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" dir="rtl" style="white-space:pre-line">'
      'שלום עולם\nמה שלומך</div>',
    );
    final rights = {for (final (_, right) in _lines(doc, 'd')) right};
    expect(rights, {300});
  });

  test('a line of Latin text in a right-to-left block does not move', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout('<div id="d" dir="rtl">Hello world<br>שלום</div>');
    final rights = {for (final (_, right) in _lines(doc, 'd')) right};
    expect(rights, {300});
  });
}
