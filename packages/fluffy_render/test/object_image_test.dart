import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// An <object> whose data is a picture shows the picture, sized and drawn as
// an <img> of the same data would be, and its fallback content only when
// the picture does not load, as Chrome does. w3.org's spec figures are
// `<object data="grid-shorthand.svg" type="image/svg+xml">` with a list in
// them: the list stood 192px tall where Chrome draws the 735x322 figure.
final class _Pictures extends ReplacedSizes {
  _Pictures(this.picture);

  final ui.Image picture;

  @override
  ui.Image? imageForUrl(String url) => switch (url) {
    'pic.png' => picture,
    _ => null,
  };
}

Future<ui.Image> _solid(int width, int height) {
  final completer = Completer<ui.Image>();
  final bytes = Uint8List(width * height * 4)
    ..fillRange(0, width * height * 4, 255);
  ui.decodeImageFromPixels(
    bytes,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

FluffyDocument _page(ReplacedSizes sizes, String body) {
  final doc = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: sizes,
  );
  doc.extraSheets.add('html { font: 10px/10px Ahem } body { margin: 0 }');
  doc.loadString('<!DOCTYPE html>$body');
  doc.pump(400, 300);
  addTearDown(doc.dispose);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an object of a picture is as big as the picture', () async {
    final doc = _page(
      _Pictures(await _solid(120, 50)),
      '<div><object id="o" data="pic.png" type="image/png">'
      '<p id="f">fallback text</p></object></div>',
    );
    final rect = doc.layout.borderBoxInDocument(doc.byId('o'));
    expect(rect.width, 120);
    expect(rect.height, 50);
  });

  test('a width scales the picture, which keeps its proportions', () async {
    final doc = _page(
      _Pictures(await _solid(120, 50)),
      '<div style="width:60px"><object id="o" data="pic.png" '
      'style="max-width:100%"><p>fallback</p></object></div>',
    );
    final rect = doc.layout.borderBoxInDocument(doc.byId('o'));
    expect(rect.width, 60);
    expect(rect.height, 25);
  });

  test('an object whose picture does not load shows its fallback', () async {
    final doc = _page(
      _Pictures(await _solid(120, 50)),
      '<div id="d"><object id="o" data="missing.png" type="image/png">'
      '<p id="f" style="margin:0">fallback</p></object></div>',
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('d')).height, 10);
  });

  test('an object of another type keeps its fallback', () async {
    final doc = _page(
      _Pictures(await _solid(120, 50)),
      '<div id="d"><object id="o" data="pic.png" type="text/html">'
      '<p id="f" style="margin:0">fallback</p></object></div>',
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('d')).height, 10);
  });
}
