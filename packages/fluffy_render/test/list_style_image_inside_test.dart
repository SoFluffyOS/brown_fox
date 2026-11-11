import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inside `list-style-image` marker draws its picture at the start of
// the first line, its bottom on the baseline, and the text starts 7px
// after it, as Chrome lays it out; it was drawn as the type's marker.
final class _Square extends ReplacedSizes {
  const _Square();

  @override
  SvgImage? svgForUrl(String url) {
    if (url != 'square.svg') return null;
    return SvgImage.parse(
      '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
      '<rect width="10" height="10" fill="red"/></svg>',
      fonts: FontResolver().svg,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the picture stands inside the first line', () async {
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Square(),
    );
    doc.extraSheets.add('body { margin: 0; background: #fff }');
    doc.loadString(
      '<!DOCTYPE html><ul style="margin:0;padding-left:30px;'
      'font:16px/20px Ahem;color:#fff;list-style:url(square.svg) inside">'
      '<li><span id="t" style="display:inline-block">x</span></li></ul>',
    );
    doc.pump(100, 60);
    final px = await renderPixels(doc, width: 100, height: 60);
    int red(int color) => (color >> 16) & 0xFF;
    int green(int color) => (color >> 8) & 0xFF;
    expect(red(px.at(35, 10)), greaterThan(200));
    expect(green(px.at(35, 10)), lessThan(60));
    expect(doc.boxOf('t').x, 47);
  });
}
