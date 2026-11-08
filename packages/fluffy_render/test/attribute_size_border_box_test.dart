import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture is 120 by 60.
final class _Wide extends ReplacedSizes {
  @override
  ui.Size? imageSize(int node) => const ui.Size(120, 60);
}

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// The width and height attributes of a picture are hints for its width and
// height, so under box-sizing: border-box they size the border box, its
// padding inside them, as Chrome sizes it (ghpricing's padded logos, 32px
// too tall). The sizes are headless Chrome's.
void main() {
  (double, double) sizeOf(String picture, ReplacedSizes sizes) {
    final document = FluffyDocument(replacedSizes: sizes);
    document.extraSheets.add(
      'body { margin: 0 } img { display: block; padding: 16px } '
      '.bb { box-sizing: border-box }',
    );
    document.loadString('<!DOCTYPE html>$picture');
    document.pump(800, 600);
    final node = document.byId('i');
    return (document.layout.width(node), document.layout.height(node));
  }

  test('a height attribute under border-box sizing', () {
    expect(
      sizeOf('<img id="i" class="bb" src="p.png" height="60">', _Wide()),
      (88, 60),
    );
  });

  test('a width attribute under border-box sizing', () {
    expect(
      sizeOf('<img id="i" class="bb" src="p.png" width="100">', _Wide()),
      (100, 66),
    );
  });

  test('both attributes on a picture that did not load', () {
    expect(
      sizeOf(
        '<img id="i" class="bb" src="p.png" width="80" height="60">',
        _Failed(),
      ),
      (80, 60),
    );
  });

  test('content-box sizing still adds the padding', () {
    expect(
      sizeOf('<img id="i" src="p.png" height="60">', _Wide()),
      (152, 92),
    );
  });
}
