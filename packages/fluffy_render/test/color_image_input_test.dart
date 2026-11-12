import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pictures of 40 by 20 pixels.
final class _Pictures extends ReplacedSizes {
  const _Pictures();

  @override
  ui.Size? imageSize(int node) => const ui.Size(40, 20);
}

FluffyDocument _page(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: const _Pictures(),
  );
  document.extraSheets.add('body { margin: 0 }');
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// A color input is 50 by 27 pixels across its border, a size the
/// user-agent sheet gives it, and an image input has no padding, as Chrome
/// lays them out (checked with tool/geometry.sh, probe pages t853 and
/// t861).
void main() {
  (double, double) size(FluffyDocument document, String id) {
    final box = document.layout.borderBoxInDocument(document.byId(id));
    return (box.width, box.height);
  }

  test('a color input is 50 by 27', () {
    final document = _page(
      '<input id="a" type="color"><br>'
      '<input id="b" type="color" style="width:80px;padding:0"><br>'
      '<div style="display:grid;grid-template-columns:100px;'
      'grid-template-rows:60px"><input id="c" type="color"></div>',
    );
    expect(size(document, 'a'), (50, 27));
    expect(size(document, 'b'), (80, 27));
    expect(size(document, 'c'), (50, 27));
  });

  test('an image input is as large as its picture', () {
    final document = _page('<input id="a" type="image" src="a.png">');
    expect(size(document, 'a'), (40, 20));
  });
}
