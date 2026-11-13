import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, out of a line and given a height but no
// width, is a block as wide as what its fallback holds: the 16px icon when it
// has no alt attribute, nothing when its alt is empty, as headless Chrome
// lays it out in a flex row, a float or a shrink-to-fit box.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add(
      'body { margin: 0; font: 16px/20px sans-serif } '
      '.f { display: flex; width: 300px; align-items: flex-start }',
    );
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  (double, double) size(FluffyDocument document, String id) {
    final node = document.byId(id);
    return (document.layout.width(node), document.layout.height(node));
  }

  test('a flex item is as wide as the icon', () {
    final document = page(
      '<div class="f"><img id="a" src="missing.png" height="40">'
      '<img id="b" src="missing.png" height="10"></div>',
    );
    expect(size(document, 'a'), (16, 40));
    expect(size(document, 'b'), (16, 10));
  });

  test('a column item that does not stretch is as wide as the icon', () {
    final document = page(
      '<div class="f" style="flex-direction:column">'
      '<img id="a" src="missing.png" height="40"></div>',
    );
    expect(size(document, 'a'), (16, 40));
  });

  test('a float or an inline block around it is as wide as the icon', () {
    final document = page(
      '<div id="f" style="float:left"><img src="missing.png" height="40" '
      'style="display:block"></div>'
      '<div id="i" style="display:inline-block"><img src="missing.png" '
      'height="40" style="display:block"></div>',
    );
    expect(document.layout.width(document.byId('f')), 16);
    expect(document.layout.width(document.byId('i')), 16);
  });

  test('with an empty alt it holds nothing', () {
    final document = page(
      '<div class="f"><img id="a" src="missing.png" alt="" height="40">'
      '</div>',
    );
    expect(document.layout.width(document.byId('a')), 0);
  });
}
