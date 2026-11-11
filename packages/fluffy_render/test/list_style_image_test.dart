import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `list-style-image` draws its picture as an outside marker, its bottom
// on the first line's baseline and 7px before the content edge, as Chrome
// draws it; the `list-style` shorthand sets it. While the picture is not
// there the marker its type names stands in. It was dropped as unknown.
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

  Future<Pixels> render(String list) {
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Square(),
    );
    doc.extraSheets.add('body { margin: 0; background: #fff }');
    doc.loadString(
      '<!DOCTYPE html><ul style="margin:0;padding-left:30px;'
      'font:16px/20px Ahem;color:#fff;$list"><li>x</li></ul>',
    );
    doc.pump(100, 60);
    return renderPixels(doc, width: 100, height: 60);
  }

  bool isRed(int color) =>
      (color >> 16) & 0xFF > 200 && (color >> 8) & 0xFF < 60;

  test('the picture is the marker', () async {
    final px = await render('list-style-image:url(square.svg)');
    expect(isRed(px.at(18, 10)), isTrue);
    expect(isRed(px.at(25, 10)), isFalse);
    expect(isRed(px.at(18, 2)), isFalse);
  });

  test('the shorthand sets it', () async {
    final px = await render('list-style:url(square.svg) square');
    expect(isRed(px.at(18, 10)), isTrue);
  });

  test('a missing picture leaves the marker of the type', () async {
    final px = await render(
      'list-style-image:url(missing.svg);list-style-type:square',
    );
    expect(isRed(px.at(18, 10)), isFalse);
  });
}
