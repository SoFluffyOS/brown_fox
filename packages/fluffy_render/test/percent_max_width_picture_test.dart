import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that failed to load keeps the width its attributes give in a
// min-content size under a percentage max-width, as Chrome measures it: a
// shrink-to-fit box, an auto grid track or a flex item's automatic minimum
// around a missing 1600px picture with `max-width: 100%` is 1600px wide
// (openprops' gallery card, 411px in the engine). A percentage width still
// lets it shrink, and a loaded picture shrinks under either (see
// compressible_image_test). The sizes are headless Chrome's.
void main() {
  const picture = '<img id="p" width="1600" height="960" src="missing.png" ';

  double widthOf(String html, String id) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add('body { margin: 0 } .w { width: 300px }');
    document.loadString('<!DOCTYPE html>$html');
    document.pump(1280, 800);
    return document.layout.width(document.byId(id));
  }

  test('an inline block around it', () {
    expect(
      widthOf(
        '<div class="w"><div id="b" style="display:inline-block">'
            '${picture}style="max-width:100%;height:auto"></div></div>',
        'b',
      ),
      1600,
    );
  });

  test('an auto grid track around it', () {
    expect(
      widthOf(
        '<div class="w"><div style="display:grid;grid-template-columns:auto">'
            '<div id="c">${picture}style="max-width:100%;height:auto"></div>'
            '</div></div>',
        'c',
      ),
      1600,
    );
  });

  test('a percentage width still shrinks to its container', () {
    expect(
      widthOf(
        '<div class="w"><div style="display:grid;grid-template-columns:auto">'
            '<div id="c">${picture}style="width:100%;height:auto"></div>'
            '</div></div>',
        'c',
      ),
      300,
    );
  });
}
