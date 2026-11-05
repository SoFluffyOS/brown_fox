import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pictures of 250 by 125 pixels, or none loaded yet.
final class _Pictures extends ReplacedSizes {
  const _Pictures({required this.loaded});

  final bool loaded;

  @override
  ui.Size? imageSize(int node) => switch (loaded) {
    true => const ui.Size(250, 125),
    false => null,
  };
}

FluffyDocument _page(String html, {bool loaded = true}) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: _Pictures(loaded: loaded),
  );
  document.extraSheets.add('body { margin: 0 }');
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// The size a picture's `width` and `height` attributes give is a
/// presentational hint in Chrome: a style that sets `width` or `height` to
/// `auto` sets it aside, and the picture's own ratio gives that size, or
/// the attributes' ratio while it has not loaded.
void main() {
  (double, double) size(FluffyDocument document) {
    final box = document.layout.borderBoxInDocument(document.byId('i'));
    return (box.width, box.height);
  }

  test('width: auto takes the width from the height and the picture', () {
    final document = _page(
      '<img id="i" src="a.png" width="100" height="100" style="width:auto">',
    );
    expect(size(document), (100 * 2, 100));
  });

  test('height: auto takes the height from the width and the picture', () {
    final document = _page(
      '<img id="i" src="a.png" width="100" height="100" style="height:auto">',
    );
    expect(size(document), (100, 50));
  });

  test('both auto: the picture\'s own size', () {
    final document = _page(
      '<img id="i" src="a.png" width="100" height="100" '
      'style="width:auto;height:auto">',
    );
    expect(size(document), (250, 125));
  });

  test('before it loads, the attributes keep their ratio', () {
    final document = _page(
      '<img id="i" src="a.png" width="200" height="100" style="height:auto">',
      loaded: false,
    );
    expect(size(document), (200, 100));
  });

  test('the size a <source> gives is set aside as well', () {
    final document = _page(
      '<picture><source srcset="b.png" width="100" height="100">'
      '<img id="i" src="a.png" style="width:auto"></picture>',
    );
    expect(size(document), (200, 100));
  });
}
