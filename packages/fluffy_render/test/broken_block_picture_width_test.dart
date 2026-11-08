import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, out of a line and given one size, is the
// block of its icon and its `alt` text, and a shrink-to-fit box around it
// is as wide as that block's content wants, as Chrome sizes it: the icon
// and the text on one line at most, the longest word at least. It was as
// wide as its height, as a square picture (ghpricing's testimonial logos).
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add('body { margin: 0; font: 14px/21px sans-serif }');
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  test('a block picture with a height attribute in a shrink-to-fit box', () {
    final document = page(
      '<div id="w" style="display:inline-block"><img alt="Trustpilot" '
      'height="60" src="x.svg" style="display:block"></div>'
      '<span id="t" style="display:inline-block">Trustpilot</span>',
    );
    final layout = document.layout;
    final text = layout.width(document.byId('t'));
    expect(layout.width(document.byId('w')), closeTo(16 + text, 1));
  });
}
