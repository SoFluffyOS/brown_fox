import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, shows no alt text and whose height follows its
// proportions stands on the bottom of its fallback box: the 16px icon in a 1px
// border and 1px padding, 20px below the top of its content whatever the font,
// as headless Chrome lays it out. Under 18px wide the icon is hidden and the
// picture stands on the top of its content.
void main() {
  FluffyDocument page(String picture, {String font = '16px/20px'}) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add(
      'body { margin: 0; font: $font sans-serif } '
      '#b { display: inline-block; width: 1px; height: 0 }',
    );
    document.loadString(
      '<!DOCTYPE html><div><span id="b"></span>$picture</div>',
    );
    document.pump(800, 600);
    return document;
  }

  double offset(FluffyDocument document) =>
      document.layout.y(document.byId('b')) -
      document.layout.y(document.byId('i'));

  test('height auto against the attributes: 20px down at any font', () {
    const picture =
        '<img id="i" src="missing.png" width="200" height="100" '
        'style="width:100px;height:auto">';
    expect(offset(page(picture)), 20);
    expect(offset(page(picture, font: '40px/normal')), 20);
  });

  test('its padding and border come before the fallback box', () {
    final document = page(
      '<img id="i" src="missing.png" width="200" height="100" '
      'style="width:100px;height:auto;padding:5px;border:3px solid">',
    );
    expect(offset(document), 28);
  });

  test('too narrow for the icon: it stands on its content top', () {
    final document = page(
      '<img id="i" src="missing.png" width="50" height="50" '
      'style="width:10px;height:auto">',
    );
    expect(offset(document), 0);
  });

  test('a box shorter than the fallback stands on its bottom', () {
    final document = page(
      '<img id="i" src="missing.png" width="200" height="100" '
      'style="width:100px;height:auto;max-height:10px">',
    );
    expect(offset(document), 10);
  });
}
