import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load keeps the box its style gives when that box
// is definite on both axes: a width or height with an aspect-ratio for the
// other, or an absolutely positioned one held between its insets, as Chrome
// keeps it; given one size alone it is its 16px icon. The sizes are
// headless Chrome's (openprops' flipped caption picture, 106px tall there
// and 16px in the engine).
void main() {
  (double, double) sizeOf(String picture) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add(
      'body { margin: 0; font: 16px/24px sans-serif } '
      '.c { position: relative; width: 300px; height: 100px }',
    );
    document.loadString('<!DOCTYPE html><div class="c">$picture</div>');
    document.pump(800, 600);
    final node = document.byId('i');
    return (document.layout.width(node), document.layout.height(node));
  }

  test('a width and an aspect-ratio', () {
    expect(
      sizeOf(
        '<img id="i" src="x.png" style="width:230px;aspect-ratio:230/210">',
      ),
      (230, 210),
    );
  });

  test('a height and an aspect-ratio', () {
    expect(
      sizeOf('<img id="i" src="x.png" style="height:40px;aspect-ratio:2">'),
      (80, 40),
    );
  });

  test('absolutely positioned between its insets', () {
    expect(
      sizeOf('<img id="i" src="x.png" style="position:absolute;inset:0">'),
      (300, 100),
    );
  });

  test('between its insets, its width and height attributes kept', () {
    expect(
      sizeOf(
        '<img id="i" src="x.png" width="50" height="20" '
        'style="position:absolute;inset:0">',
      ),
      (50, 20),
    );
  });

  test('a width alone: its icon', () {
    expect(
      sizeOf('<img id="i" src="x.png" style="width:230px">'),
      (16, 16),
    );
  });
}
