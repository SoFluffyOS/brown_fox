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
  document.extraSheets.add('body { margin: 0 }');
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// A picture in a flex row whose width or max-width is a percentage keeps
/// its natural width as its automatic minimum: the content size suggestion
/// is the picture's own size, even though such a picture gives nothing to
/// the min-content width of a block around it, as Chrome lays it out
/// (checked with tool/geometry.sh, probe pages t854 and t856).
void main() {
  (double, double) size(FluffyDocument document, String id) {
    final box = document.layout.borderBoxInDocument(document.byId(id));
    return (box.width, box.height);
  }

  test('a max-width: 100% picture does not shrink below its own width', () {
    final document = _page(
      '<div style="display:flex;width:150px">'
      '<img id="a" src="a.png" style="max-width:100%">'
      '<img id="b" src="a.png" style="max-width:100%"></div>'
      '<div style="display:flex;width:150px">'
      '<div id="c" style="width:100%">x</div>'
      '<img id="d" src="a.png" style="width:30%"></div>',
    );
    expect(size(document, 'a'), (100, 50));
    expect(size(document, 'b'), (100, 50));
    expect(size(document, 'd'), (45, 22.5));
    expect(size(document, 'c').$1, 105);
  });

  test('a percentage width is the minimum when it is the smaller', () {
    final document = _page(
      '<div style="display:flex;width:150px">'
      '<img id="a" src="a.png" style="width:50%">'
      '<img id="b" src="a.png" style="width:50%">'
      '<img id="c" src="a.png" style="width:50%"></div>'
      '<div style="display:flex;width:150px">'
      '<img id="d" src="a.png" style="width:100%">'
      '<img id="e" src="a.png" style="flex:1"></div>'
      '<div style="display:flex;width:100px">'
      '<img id="f" src="a.png" style="width:50%;padding:5px"></div>',
    );
    expect(size(document, 'a'), (75, 37.5));
    expect(size(document, 'c'), (75, 37.5));
    expect(size(document, 'd'), (100, 50));
    expect(size(document, 'e'), (100, 50));
    expect(size(document, 'f'), (60, 35));
  });

  test('min-width: 0 and a clipping picture still shrink', () {
    final document = _page(
      '<div style="display:flex;width:100px">'
      '<img id="a" src="a.png" style="width:100%;min-width:0">'
      '<img id="b" src="a.png" style="width:100%;overflow:hidden"></div>',
    );
    expect(size(document, 'a').$1, 50);
    expect(size(document, 'b').$1, 50);
  });
}
