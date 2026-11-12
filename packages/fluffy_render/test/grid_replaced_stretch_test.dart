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
  document.extraSheets.add(
    'body { margin: 0 } '
    '.g { display: grid; grid-template-columns: repeat(4, 100px); '
    'grid-template-rows: 80px }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// In a grid, form controls are stretched across their area by `normal`
/// alignment as boxes are, and a picture, which `normal` leaves at its own
/// size, is stretched where `stretch` is asked for, its other side
/// following its ratio, as Chrome lays them out (checked with
/// tool/geometry.sh, probe pages t860 and t861).
void main() {
  (double, double) size(FluffyDocument document, String id) {
    final box = document.layout.borderBoxInDocument(document.byId(id));
    return (box.width, box.height);
  }

  test('form controls fill their area', () {
    final document = _page(
      '<div class="g"><input id="a"><select id="b"><option>s</option>'
      '</select><textarea id="c"></textarea>'
      '<input id="d" type="checkbox"></div>',
    );
    expect(size(document, 'a'), (100, 80));
    expect(size(document, 'b'), (100, 80));
    expect(size(document, 'c'), (100, 80));
    // Less its margins: 3px above and below, 4px before and 3px after.
    expect(size(document, 'd'), (93, 74));
  });

  test('pictures stretch where stretch is asked for', () {
    final document = _page(
      '<div class="g"><img id="a" src="a.png" style="align-self:stretch">'
      '<img id="b" src="a.png" style="justify-self:stretch">'
      '<img id="c" src="a.png" style="place-self:stretch">'
      '<img id="d" src="a.png"></div>'
      '<div class="g" style="place-items:stretch">'
      '<img id="e" src="a.png" style="max-height:50px">'
      '<img id="f" src="a.png" style="width:30px">'
      '<canvas id="h" width="40" height="20"></canvas>'
      '<img id="i" src="a.png" style="margin:5px;justify-self:auto"></div>',
    );
    expect(size(document, 'a'), (160, 80));
    expect(size(document, 'b'), (100, 50));
    expect(size(document, 'c'), (100, 80));
    expect(size(document, 'd'), (40, 20));
    expect(size(document, 'e'), (100, 50));
    expect(size(document, 'f'), (30, 80));
    expect(size(document, 'h'), (100, 80));
    expect(size(document, 'i'), (90, 70));
  });
}
