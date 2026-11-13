import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture loads as 100x50.
final class _Pictures extends ReplacedSizes {
  @override
  ui.Size? imageSize(int node) => const ui.Size(100, 50);
}

// The width and height attributes of a picture are presentational hints for
// its width and height (HTML 15.4.3), so a flex item they size is not
// stretched across the line, as headless Chrome lays it out; `height: auto`
// sets the attribute aside and the picture stretches again.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument(replacedSizes: _Pictures());
    document.extraSheets.add(
      'body { margin: 0 } '
      '.f { display: flex; width: 300px } '
      '.c { display: flex; flex-direction: column; width: 300px } '
      '.t { width: 20px; height: 76px }',
    );
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  (double, double) size(FluffyDocument document, String id) {
    final node = document.byId(id);
    return (document.layout.width(node), document.layout.height(node));
  }

  test('a height attribute keeps a row item its height', () {
    final document = page(
      '<div class="f"><img id="a" src="p.png" width="80" height="40">'
      '<img id="b" src="p.png" height="40">'
      '<img id="c" src="p.png" width="80" height="40" style="height:auto">'
      '<div class="t"></div></div>',
    );
    expect(size(document, 'a'), (80, 40));
    expect(size(document, 'b'), (80, 40));
    expect(size(document, 'c'), (80, 76));
  });

  test('a width attribute keeps a column item its width', () {
    final document = page(
      '<div class="c"><img id="a" src="p.png" width="80" height="40">'
      '<img id="b" src="p.png"></div>',
    );
    expect(size(document, 'a'), (80, 40));
    expect(size(document, 'b'), (300, 150));
  });

  test('stretched to a set height, a width attribute keeps its width', () {
    final document = page(
      '<div class="f" style="height:100px">'
      '<img id="a" src="p.png" width="80" height="40" style="height:auto">'
      '</div>',
    );
    expect(size(document, 'a'), (80, 100));
  });

  test('a video keeps the size its attributes give', () {
    final document = page(
      '<div class="f"><video id="v" width="80" height="40"></video>'
      '<div class="t"></div></div>',
    );
    expect(size(document, 'v'), (80, 40));
  });
}
