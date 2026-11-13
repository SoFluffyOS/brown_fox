import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture loads as 100x50.
final class _Pictures extends ReplacedSizes {
  @override
  ui.Size? imageSize(int node) => const ui.Size(100, 50);
}

// A width attribute is a presentational hint for `width`, so a picture that
// has one keeps that width when CSS gives it a height or a max-height: its
// ratio does not carry the height over into its width, in a flex row or in
// the width a shrink-to-fit box takes from it, as headless Chrome lays it
// out. Without the attribute the ratio gives the width.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument(replacedSizes: _Pictures());
    document.extraSheets.add(
      'body { margin: 0 } '
      '.f { display: flex; width: 300px } '
      'img { vertical-align: top }',
    );
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  (double, double) size(FluffyDocument document, String id) {
    final node = document.byId(id);
    return (document.layout.width(node), document.layout.height(node));
  }

  test('a flex row keeps the width the attribute gives', () {
    final document = page(
      '<div class="f"><img id="a" src="p.png" width="80" height="40" '
      'style="height:60px"><img id="b" src="p.png" width="80" '
      'style="height:60px"><img id="c" src="p.png" style="height:60px">'
      '</div>',
    );
    expect(size(document, 'a'), (80, 60));
    expect(size(document, 'b'), (80, 60));
    expect(size(document, 'c'), (120, 60));
  });

  test('a max-height does not narrow it either', () {
    final document = page(
      '<div class="f"><img id="a" src="p.png" width="80" height="40" '
      'style="max-height:20px"></div>',
    );
    expect(size(document, 'a'), (80, 20));
  });

  test('a shrink-to-fit box is as wide as the attribute', () {
    final document = page(
      '<div id="box" style="display:inline-block"><img src="p.png" '
      'width="80" height="40" style="height:60px"></div>',
    );
    expect(document.layout.width(document.byId('box')), 80);
  });
}
