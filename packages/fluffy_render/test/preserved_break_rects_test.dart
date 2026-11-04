import 'dart:io';
import 'dart:ui' as ui;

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
    'body { margin: 0; font: 16px sans-serif } div { width: 360px }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// The rects of the text in [id], rounded to tenths.
List<List<double>> _rects(FluffyDocument doc, String id) {
  final node = doc.arena.firstChildIdx[doc.byId(id)];
  double tenth(double value) => (value * 10).roundToDouble() / 10;
  return [
    for (final ui.Rect rect in ClientRects(
      doc.layout,
    ).textRects(node, 0, doc.arena.textOf(node).length))
      [tenth(rect.left), tenth(rect.top), tenth(rect.width)],
  ];
}

// The rects of text whose new lines are kept, as Chrome lists them (line
// probe page rtlbreaks): each new line a rect of no width where its line
// ends, before the line's text where the line reads from the right.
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

  test('a new line read from the right comes before its line', () {
    if (!_available) return markTestSkipped('the font is not installed');
    for (final whiteSpace in ['pre', 'pre-line']) {
      final doc = _layout(
        '<div id="d" dir="rtl" style="white-space:$whiteSpace">שלום עולם\n'
        'מה שלומך</div>',
      );
      expect(_rects(doc, 'd'), [
        [287.9, 0, 0],
        [287.9, 0, 72.1],
        [290.6, 18, 69.4],
      ]);
    }
  });

  test('an empty line has the rect of its new line alone', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" style="white-space:pre">one two\n\n\nthree</div>'
      '<div id="e" style="white-space:pre-line">one two\n\nthree</div>'
      '<div id="f" dir="rtl" style="white-space:pre">שלום\n\nהיום</div>',
    );
    expect(_rects(doc, 'd'), [
      [0, 0, 56],
      [56, 0, 0],
      [0, 18, 0],
      [0, 36, 0],
      [0, 54, 36.5],
    ]);
    expect(_rects(doc, 'e'), [
      [0, 72, 56],
      [56, 72, 0],
      [0, 90, 0],
      [0, 108, 36.5],
    ]);
    expect(_rects(doc, 'f'), [
      [324.8, 126, 0],
      [324.8, 126, 35.2],
      [360, 144, 0],
      [330.7, 162, 29.3],
    ]);
  });
}
