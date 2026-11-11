import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A list marker taller than the text of its item's first line makes that
// line taller, as Chrome lays it out: the marker is a box of its own style
// on the line's baseline. Outside, only how far it reaches above the
// baseline counts; inside, it is on the line and both sides count. In
// 16px/20px Ahem the text reaches 15 above the baseline and 5 below.
final class _Square extends ReplacedSizes {
  const _Square();

  @override
  SvgImage? svgForUrl(String url) {
    if (url != 'tall.svg') return null;
    return SvgImage.parse(
      '<svg xmlns="http://www.w3.org/2000/svg" width="30" height="30"/>',
      fonts: FontResolver().svg,
    );
  }
}

FluffyDocument _layout(String css, String body) {
  final doc = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: const _Square(),
  );
  doc.extraSheets.add(
    'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
    'font: 16px/20px Ahem } $css',
  );
  doc.loadString('<!DOCTYPE html>$body');
  doc.pump(300, 400);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a marker in a larger font raises the first line', () {
    final doc = _layout(
      'li::marker { font-size: 40px }',
      '<ul><li id="a">x</li><li id="b">y<br>z</li></ul>',
    );
    // 40px text in a 20px line reaches 32 - 10 = 22 above the baseline.
    expect(doc.boxOf('a').height, 27);
    expect(doc.boxOf('b').height, 47);
  });

  test('an outside marker does not count below the baseline', () {
    final doc = _layout(
      'li::marker { line-height: 60px }',
      '<ul><li id="a">x</li></ul>',
    );
    expect(doc.boxOf('a').height, 40);
  });

  test('a tall picture raises the first line, outside and inside', () {
    final doc = _layout(
      '',
      '<ul style="list-style-image:url(tall.svg)"><li id="a">x</li></ul>'
          '<ul style="list-style:url(tall.svg) inside"><li id="b">x</li></ul>',
    );
    expect(doc.boxOf('a').height, 35);
    expect(doc.boxOf('b').height, 35);
  });

  test('a marker no taller than the text leaves the line alone', () {
    final doc = _layout(
      'li::marker { font-size: 8px }',
      '<ul><li id="a">x</li></ul><ul><li id="b">x</li></ul>',
    );
    expect(doc.boxOf('a').height, 20);
    expect(doc.boxOf('b').height, 20);
  });
}
