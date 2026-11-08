import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture in a line that did not load, has an empty alt and is not given
// both its sizes stands for nothing: an empty inline box, whatever width it
// is given, as Chrome lays it out (0x0 there; it was as wide as its width).
void main() {
  test('an empty-alt broken picture with a width alone is 0 wide', () {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add('body { margin: 0 }');
    document.loadString(
      '<!DOCTYPE html><div><img id="i" src="x.png" alt="" '
      'style="width:230px"></div>',
    );
    document.pump(800, 600);
    final node = document.byId('i');
    expect(
      (document.layout.width(node), document.layout.height(node)),
      (0, 0),
    );
  });
}
