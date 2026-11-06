import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final _fonts = FontResolver(
  sansSerif: 'Ahem',
  monospace: 'Ahem',
  serif: 'Ahem',
);

/// Every picture is a 100px square, red on its left half and blue on its
/// right.
final class _Halves extends ReplacedSizes {
  _Halves() : _svg = SvgImage.parse(_source, fonts: _fonts.svg);

  static const _source =
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
      'viewBox="0 0 100 100"><rect width="50" height="100" fill="#ff0000"/>'
      '<rect x="50" width="50" height="100" fill="#0000ff"/></svg>';

  final SvgImage? _svg;

  @override
  ui.Size? imageSize(int node) => const ui.Size(100, 100);

  @override
  SvgImage? svgImage(int node) => _svg;
}

/// Every picture is a 100px square drawn in pixels.
final class _Raster extends ReplacedSizes {
  _Raster() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const ui.Rect.fromLTWH(0, 0, 100, 100),
      ui.Paint()..color = const ui.Color(0xFFFF0000),
    );
    _image = recorder.endRecording().toImageSync(100, 100);
  }

  late final ui.Image _image;

  @override
  ui.Size? imageSize(int node) => const ui.Size(100, 100);

  @override
  ui.Image? image(int node) => _image;
}

Future<Pixels> _render(String style) async {
  final document = FluffyDocument(fonts: _fonts, replacedSizes: _Halves());
  document.extraSheets.add('body { margin: 0 }');
  document.loadString(
    '<!doctype html><img src="a.svg" style="display:block;'
    'width:50px;height:100px;$style">',
  );
  document.pump(200, 120);
  return renderPixels(document, width: 200, height: 120);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('object-fit: cover fills the box and cuts the rest away', () async {
    final px = await _render('object-fit:cover');
    // Scaled to the 100px height, the middle 50px show: red, then blue.
    expect(px.at(10, 5), 0xFFFF0000);
    expect(px.at(40, 95), 0xFF0000FF);
    expect(px.at(60, 50), 0xFFFFFFFF);
  });

  test('object-position moves the picture inside the box', () async {
    final px = await _render('object-fit:cover;object-position:100% 0');
    expect(px.at(10, 5), 0xFF0000FF);
    expect(px.at(40, 95), 0xFF0000FF);
  });

  test(
    'a picture in a box of no size is not drawn, whatever its fit',
    () async {
      final document = FluffyDocument(fonts: _fonts, replacedSizes: _Raster());
      document.extraSheets.add('body { margin: 0 }');
      document.loadString(
        '<!doctype html><div style="width:0"><img src="a.png" '
        'style="display:block;width:100%;aspect-ratio:4/3;object-fit:cover">'
        '</div>',
      );
      document.pump(200, 120);
      final px = await renderPixels(document, width: 200, height: 120);
      expect(px.at(1, 1), 0xFFFFFFFF);
    },
  );
}
