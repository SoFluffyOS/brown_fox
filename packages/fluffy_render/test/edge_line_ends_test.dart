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
    'body { margin: 0; font: 16px sans-serif } div { width: 130px } '
    'b { font-weight: normal; margin: 0 4px 0 9px; padding: 0 3px 0 6px; '
    'border: solid #333; border-width: 0 2px 0 5px }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

ui.Rect _box(FluffyDocument doc, String id) =>
    ClientRects(doc.layout).of(doc.byId(id)).first;

/// The rects of the last text node in [id].
List<ui.Rect> _lastText(FluffyDocument doc, String id) {
  var node = doc.arena.lastChildIdx[doc.byId(id)];
  while (doc.arena.isElement(node)) {
    node = doc.arena.prevSiblingIdx[node];
  }
  return ClientRects(
    doc.layout,
  ).textRects(node, 0, doc.arena.textOf(node).length);
}

/// The rects of the first text node in [id].
List<ui.Rect> _text(FluffyDocument doc, String id) {
  var node = doc.arena.firstChildIdx[doc.byId(id)];
  while (doc.arena.isElement(node)) {
    node = doc.arena.nextSiblingIdx[node];
  }
  return ClientRects(
    doc.layout,
  ).textRects(node, 0, doc.arena.textOf(node).length);
}

// A line that wraps right after the end of an inline box closed after a
// space, as Chrome lays it out (line probe page hangedge): a collapsible
// space is taken out of the line, kept spaces hang, and the end of the box
// counts as the line's content, past the line's edge if need be.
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

  test('a line read from the right drops the space before the box end', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" dir="rtl">שלום עולם <b id="a">יפה </b>שלום עולם יפה</div>',
    );
    expect(_box(doc, 'a').left, closeTo(9.73, 0.5));
    expect(_box(doc, 'a').width, closeTo(39.73, 0.5));
    expect(_text(doc, 'd').first.left, closeTo(53.47, 0.5));
    expect(_text(doc, 'd').first.right, closeTo(130, 0.5));
  });

  test('a box end that overflows the line starts it at its start', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" style="text-align:right">abcd efgh <b id="a">ijkm </b>'
      'abcd efgh ijk</div>',
    );
    expect(_text(doc, 'd').first.left, closeTo(0, 0.5));
    expect(_box(doc, 'a').left, closeTo(83.73, 0.5));
    expect(_box(doc, 'a').width, closeTo(44.44, 0.5));
  });

  test('kept spaces hang before a box end the line still counts', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" style="white-space:pre-wrap;text-align:right">abcd '
      '<b id="a">efgh   </b>ijkl mnop</div>',
    );
    expect(_text(doc, 'd').first.left, closeTo(30.72, 0.5));
    expect(_box(doc, 'a').left, closeTo(78.86, 0.5));
    expect(_box(doc, 'a').width, closeTo(60.48, 0.5));
    expect(_text(doc, 'a'), hasLength(1));
  });

  test('kept spaces before a box end in a line read from the right', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d" dir="rtl" style="white-space:pre-wrap">שלום '
      '<b id="a">עולם   </b>יפה מאוד</div>',
    );
    expect(_text(doc, 'd').first.left, closeTo(90.39, 0.5));
    expect(_box(doc, 'a').left, closeTo(24.6, 0.5));
    expect(_box(doc, 'a').width, closeTo(61.8, 0.5));
    expect(_lastText(doc, 'd').last.left, closeTo(67.75, 0.5));
  });
}
