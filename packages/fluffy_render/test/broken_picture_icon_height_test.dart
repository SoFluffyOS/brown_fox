import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, shows no alt text and whose height follows its
// proportions is no shorter than the box of its icon, 20px, when its
// min-height is auto, as headless Chrome lays it out: the fallback it holds is
// its content, which the automatic minimum of a box with a ratio keeps. A
// max-height still caps it; a picture too narrow for the icon keeps its ratio.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add('body { margin: 0; font: 16px/20px sans-serif }');
    document.loadString('<!DOCTYPE html><div style="width:400px">$body</div>');
    document.pump(800, 600);
    return document;
  }

  double height(String picture) {
    final document = page(picture);
    return document.layout.height(document.byId('i'));
  }

  const ratio = 'src="missing.png" width="200" height="10"';

  test('in a line, as a block and as a flex item it is 20px tall', () {
    expect(height('<img id="i" $ratio style="width:100px;height:auto">'), 20);
    expect(
      height(
        '<img id="i" $ratio style="width:100px;height:auto;display:block">',
      ),
      20,
    );
    expect(
      height(
        '<div style="display:flex;flex-direction:column;'
        'align-items:flex-start"><img id="i" $ratio '
        'style="width:100px;height:auto"></div>',
      ),
      20,
    );
  });

  test('its content is 20px tall inside its padding and border', () {
    expect(
      height(
        '<img id="i" $ratio '
        'style="width:100px;height:auto;padding:3px;border:2px solid">',
      ),
      30,
    );
  });

  test('a min-height of its own or a max-height takes over', () {
    expect(
      height(
        '<img id="i" $ratio style="width:100px;height:auto;min-height:0">',
      ),
      5,
    );
    expect(
      height(
        '<img id="i" $ratio style="width:100px;height:auto;max-height:15px">',
      ),
      15,
    );
  });

  test('shorter than its icon box by min-height, it stands on that box', () {
    final document = page(
      '<span id="b" style="display:inline-block;width:1px;height:0"></span>'
      '<img id="i" $ratio style="width:100px;height:auto;min-height:0">',
    );
    final offset =
        document.layout.y(document.byId('b')) -
        document.layout.y(document.byId('i'));
    expect(offset, 20);
  });

  test('too narrow for the icon it keeps its ratio', () {
    expect(
      height('<img id="i" $ratio style="width:17px;height:auto">'),
      closeTo(0.85, 0.01),
    );
    expect(height('<img id="i" $ratio style="width:18px;height:auto">'), 20);
  });
}
