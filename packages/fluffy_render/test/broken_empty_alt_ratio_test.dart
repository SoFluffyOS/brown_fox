import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, with an empty alt, a width or height and an
// aspect-ratio keeps the box those give, as Chrome keeps it: it had no size
// of its own to take the proportions from and came out 0 tall (or wide).
// The sizes are headless Chrome's.
void main() {
  (double, double) sizeOf(String style) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add('body { margin: 0 }');
    document.loadString(
      '<!DOCTYPE html><div><img id="i" src="x.png" alt="" style="$style">'
      '</div>',
    );
    document.pump(800, 600);
    final node = document.byId('i');
    return (document.layout.width(node), document.layout.height(node));
  }

  test('a width and an aspect-ratio', () {
    expect(sizeOf('width:230px;aspect-ratio:230/210'), (230, 210));
  });

  test('a height and an aspect-ratio', () {
    expect(sizeOf('height:40px;aspect-ratio:2'), (80, 40));
  });
}
