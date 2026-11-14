import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A color input stands on the bottom of its swatch, as Chrome places it
// (probe t1101 j / k / m): its content box holds the swatch's wrapper, 4px
// of padding above and below it and at least 8px tall, centred in it, and
// the swatch, at least its 2px of border, fills the wrapper's content.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css = '.m { display: inline-block; width: 4px; height: 4px }';

  /// How far below the top of the color input `#c` the baseline of its line
  /// is: the bottom of the 4px box `#m` before it.
  double baselineBelow(String style, {String row = ''}) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:20px/20px Ahem">'
      '<div style="$row"><span class="m" id="m"></span><input id="c" '
      'type="color" style="$style"></div>',
      css: css,
    );
    return doc.boxOf('m').y + 4 - doc.boxOf('c').y;
  }

  test('a color input stands on its swatch, 4px above its content bottom', () {
    // 27 tall: a 1px border and 1px padding around 23px of content.
    expect(baselineBelow(''), closeTo(21, 0.01));
    expect(
      baselineBelow('', row: 'display:flex;align-items:baseline'),
      closeTo(21, 0.01),
    );
  });

  test('a taller color input stands lower', () {
    expect(baselineBelow('height:40px'), closeTo(34, 0.01));
  });

  test('a content box shorter than the wrapper centres it', () {
    // 5px of content under 11px of border and padding: the 8px wrapper
    // starts 1.5px above it and the swatch, its 2px of border, 4px lower.
    expect(baselineBelow('padding:10px'), closeTo(15.5, 0.01));
  });
}
