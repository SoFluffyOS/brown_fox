import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String _page() {
  final buffer = StringBuffer();
  for (var index = 0; index < 60; index++) {
    buffer.write(
      '<p id="p$index">Paragraph $index has <b>bold</b> and <i>slanted</i> '
      'words that wrap across the narrow column.</p>'
      '<div style="display:flex"><span>a$index</span><span>b</span></div>',
    );
  }
  return buffer.toString();
}

List<ui.Rect> _boxes(FluffyDocument document) => [
  for (var node = 0; node < document.arena.length; node++)
    if (document.arena.isElement(node))
      document.layout.borderBoxInDocument(node),
];

void _paint(FluffyDocument document) {
  final recorder = ui.PictureRecorder();
  HtmlPainter(
    document,
  ).paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 200, 4000));
  recorder.endRecording().dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('released caches leave the page as it was once it is pumped', () {
    final document = layoutHtml(_page(), width: 200, height: 300);
    document.pump(200, 300);
    _paint(document);
    final before = _boxes(document);
    expect(document.layout.paragraphs.length, greaterThan(0));

    document.releaseCaches();
    expect(document.layout.paragraphs.length, 0);
    expect(document.layout.pictures.bytes, 0);
    _paint(document);
    expect(_boxes(document), before);

    document.releaseCaches(layout: true);
    expect(document.layout.store.runs, isEmpty);
    expect(document.layout.store.paintItems, isEmpty);
    expect(document.layout.store.capacity, lessThan(document.arena.length));
    document.pump(200, 300);
    _paint(document);
    expect(_boxes(document), before);
  });
}
