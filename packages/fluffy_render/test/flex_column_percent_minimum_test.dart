import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pictures of 100 by 50 pixels.
final class _Pictures extends ReplacedSizes {
  const _Pictures();

  @override
  ui.Size? imageSize(int node) => const ui.Size(100, 50);
}

FluffyDocument _page(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: const _Pictures(),
  );
  document.extraSheets.add(
    'body { margin: 0 } '
    '.f { display: flex; flex-direction: column; width: 150px; height: 60px }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// The automatic minimum height of an item down a column of definite
/// height is no more than its own height, a percentage of the column
/// included, even when its content is taller, as Chrome lays it out
/// (checked with tool/geometry.sh, probe page t857).
void main() {
  (double, double) size(FluffyDocument document, String id) {
    final box = document.layout.borderBoxInDocument(document.byId(id));
    return (box.width, box.height);
  }

  test('boxes with percentage heights shrink to them', () {
    final document = _page(
      '<div class="f"><div id="a" style="height:50%">'
      '<div style="height:100px"></div></div>'
      '<div id="b" style="height:50%"><div style="height:100px"></div></div>'
      '</div><div class="f"><div style="height:30px"></div>'
      '<div id="c" style="height:30%;font:10px/20px Ahem">x<br>y<br>z</div>'
      '</div>',
    );
    expect(size(document, 'a').$2, 30);
    expect(size(document, 'b').$2, 30);
    expect(size(document, 'c').$2, 18);
  });

  test('stretched pictures keep the percentage height', () {
    final document = _page(
      '<div class="f"><img id="a" src="a.png" style="height:100%">'
      '<img id="b" src="a.png" style="height:100%"></div>'
      '<div class="f"><img id="c" src="a.png" style="height:50%;padding:5px">'
      '<img id="d" src="a.png" style="height:80%;box-sizing:border-box;'
      'padding:5px"></div>'
      '<div class="f"><img src="a.png" style="flex-basis:100%">'
      '<img id="e" src="a.png" style="height:100%;flex-basis:10px"></div>',
    );
    expect(size(document, 'a'), (150, 60));
    expect(size(document, 'b'), (150, 60));
    expect(size(document, 'c').$2, 40);
    expect(size(document, 'd').$2, 48);
    expect(size(document, 'e').$2, 60);
  });

  test('a column of indefinite height keeps the content minimum', () {
    final document = _page(
      '<div class="f" style="height:auto;max-height:60px">'
      '<img id="a" src="a.png" style="height:100%">'
      '<img id="b" src="a.png" style="height:100%"></div>',
    );
    expect(size(document, 'a'), (150, 75));
    expect(size(document, 'b'), (150, 75));
  });
}
