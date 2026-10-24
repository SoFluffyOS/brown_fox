import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Pictures extends ReplacedSizes {
  _Pictures(this.picture);

  final ui.Image picture;
  final List<String> asked = [];

  @override
  ui.Image? imageForUrl(String url) {
    asked.add(url);
    return picture;
  }
}

Future<ui.Image> solid(int width, int height, List<int> rgba) {
  final completer = Completer<ui.Image>();
  final bytes = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    bytes.setRange(i * 4, i * 4 + 4, rgba);
  }
  ui.decodeImageFromPixels(
    bytes,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

FluffyDocument page(ReplacedSizes sizes, String html, String css) {
  final doc = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: sizes,
  );
  doc.extraSheets.add('html { font-size: 10px } body { margin: 0 } $css');
  doc.loadString(html);
  doc.pump(200, 100);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a ::before with content url() is as big as the picture', () async {
    final pictures = _Pictures(await solid(12, 8, [255, 0, 0, 255]));
    final doc = page(
      pictures,
      '<p id="p">ab</p>',
      'p { margin: 0 } p::before { content: url("icon.png") }',
    );
    final before = doc.arena.pseudoOf(doc.byId('p'), before: true);
    expect(before, isNot(-1));
    final rect = doc.layout.borderBoxInDocument(before);
    expect(rect.width, 12);
    expect(rect.height, 8);
    expect(pictures.asked, contains('icon.png'));
  });

  test('width and height on the generated box scale the picture', () async {
    final pictures = _Pictures(await solid(10, 10, [0, 0, 255, 255]));
    final doc = page(
      pictures,
      '<div id="d"></div>',
      '#d::after { content: url(a.png); display: inline-block; width: 30px; height: 20px }',
    );
    final after = doc.arena.pseudoOf(doc.byId('d'), before: false);
    final rect = doc.layout.borderBoxInDocument(after);
    expect(rect.width, 30);
    expect(rect.height, 20);
  });

  test('the picture is painted into the generated box', () async {
    final pictures = _Pictures(await solid(10, 10, [0, 255, 0, 255]));
    final doc = page(
      pictures,
      '<div id="d" style="width:100px"></div>',
      '#d::before { content: url(a.png); display: block }',
    );
    final px = await renderPixels(doc, width: 200, height: 100);
    expect(px.at(5, 5) & 0xFFFFFF, 0x00FF00);
    expect(px.at(50, 5) & 0xFFFFFF, 0xFFFFFF);
  });

  test('text content still works', () async {
    final pictures = _Pictures(await solid(10, 10, [0, 255, 0, 255]));
    final doc = page(
      pictures,
      '<p id="p"></p>',
      'p { margin: 0 } p::before { content: "ab" }',
    );
    expect(pictures.asked, isEmpty);
    final run = doc.layout.store.runs[doc.byId('p')]!.first;
    final paragraph = doc.layout.inline.paragraphFor(run);
    expect(paragraph.longestLine, closeTo(20, 0.01));
  });

  test('while the picture loads the box is empty', () {
    final doc = layoutHtml(
      '<p id="p">ab</p>',
      css: 'p { margin: 0 } p::before { content: url(a.png) }',
    );
    final before = doc.arena.pseudoOf(doc.byId('p'), before: true);
    expect(doc.layout.borderBoxInDocument(before).width, 0);
  });
}
