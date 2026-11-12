import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A border image may be an SVG file, sliced as Chrome slices it, and any
// border image is drawn at the screen's pixels, not stretched up from CSS
// pixels.
final class _Squares extends ReplacedSizes {
  const _Squares();

  // 30 by 30: a 10px red corner at the top left, blue elsewhere.
  @override
  SvgImage? svgForUrl(String url) {
    if (url != 'squares.svg') return null;
    return SvgImage.parse(
      '<svg xmlns="http://www.w3.org/2000/svg" width="30" height="30">'
      '<rect width="30" height="30" fill="blue"/>'
      '<rect width="10" height="10" fill="red"/></svg>',
      fonts: FontResolver().svg,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;
  const white = 0xFFFFFFFF;

  Future<Pixels> render(String borderImage, {int scale = 1}) {
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Squares(),
    );
    doc.extraSheets.add('body { margin: 0; background: #fff }');
    doc.loadString(
      '<!DOCTYPE html><div style="width:60px;height:40px;'
      'border:10px solid black;border-image:$borderImage"></div>',
    );
    doc.pump(100, 70);
    return renderPixels(doc, width: 100, height: 70, scale: scale);
  }

  test('an SVG file is sliced round the border', () async {
    final pixels = await render('url(squares.svg) 10');
    expect(pixels.at(5, 5), red);
    expect(pixels.at(40, 5), blue);
    expect(pixels.at(75, 55), blue);
    expect(pixels.at(40, 30), white);
  });

  test('it is drawn at the screen pixels', () async {
    // The corner slice is 10 image pixels: 20 at twice the pixels.
    final pixels = await render('url(squares.svg) 10', scale: 2);
    expect(pixels.at(18, 18), red);
    expect(pixels.at(10, 40), blue);
    expect(pixels.at(40, 10), blue);
  });

  test('a gradient is drawn at the screen pixels', () async {
    // Its middle falls between two screen pixels at 40px, sharp.
    final pixels = await render(
      'linear-gradient(90deg,red 50%,blue 50%) 1',
      scale: 2,
    );
    expect(pixels.at(79, 5), red);
    expect(pixels.at(80, 5), blue);
  });
}
