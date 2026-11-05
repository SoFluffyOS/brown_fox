import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

/// The image an `<img>` shows is picked as Chrome picks it: the first
/// `<source>` whose media matches and whose type it draws, then the
/// `srcset` candidate whose density suits the screen.
void main() {
  (DocumentArena, int) imageIn(String html) {
    final arena = DocumentArena(AtomTable());
    HtmlParser(arena).parse(StringSourceText(html));
    for (var node = 0; node < arena.length; node++) {
      if (arena.isElement(node) && arena.tagAtom[node] == Atoms.img) {
        return (arena, node);
      }
    }
    throw StateError('no img');
  }

  const wide = MediaEnvironment(width: 1280, height: 800);

  String? urlOf(String html, {double scale = 1}) {
    final (arena, node) = imageIn(html);
    return PictureSource.imageOf(arena, node, wide, deviceScale: scale)?.url;
  }

  test('the first source whose media matches and type is drawn is taken', () {
    const html =
        '<picture>'
        '<source srcset="small.webp" media="(max-width: 600px)">'
        '<source srcset="a.jxl" type="image/jxl">'
        '<source srcset="large.webp" type="image/webp">'
        '<img src="fallback.png"></picture>';
    expect(urlOf(html), 'large.webp');
  });

  test('without a source that fits, the image takes its own', () {
    expect(
      urlOf(
        '<picture><source srcset="s.webp" media="(max-width: 600px)">'
        '<img src="own.png"></picture>',
      ),
      'own.png',
    );
  });

  test('a density candidate is picked for the screen', () {
    const html = '<img src="one.png" srcset="two.png 2x, three.png 3x">';
    expect(urlOf(html), 'one.png');
    expect(urlOf(html, scale: 2), 'two.png');
    expect(urlOf(html, scale: 2.4), 'two.png');
    expect(urlOf(html, scale: 2.6), 'three.png');
  });

  test('a width candidate is picked against the width sizes gives', () {
    const html =
        '<img srcset="s.png 400w, m.png 800w, l.png 1600w" '
        'sizes="(max-width: 600px) 100vw, 640px">';
    final (arena, node) = imageIn(html);
    final picked = PictureSource.imageOf(arena, node, wide);
    expect(picked?.url, 'm.png');
    expect(picked?.density, closeTo(800 / 640, 0.001));
  });

  test("a source's width and height size the image it gives", () {
    const html =
        '<picture><source srcset="a.webp" width="400" height="300">'
        '<img alt="x"></picture>';
    final (arena, node) = imageIn(html);
    final sized = PictureSource.sizedBy(arena, node, wide);
    expect(arena.attribute(sized, Atoms.width), '400');
    final plain = imageIn('<img src="a.png" width="5">');
    expect(PictureSource.sizedBy(plain.$1, plain.$2, wide), plain.$2);
  });

  test('an image names one through a source of its picture, whatever its '
      'media', () {
    final (arena, node) = imageIn(
      '<picture><source srcset="a.webp" media="(max-width: 1px)">'
      '<img alt="x"></picture>',
    );
    expect(PictureSource.namesImage(arena, node), isTrue);
    final none = imageIn('<picture><img alt="x"></picture>');
    expect(PictureSource.namesImage(none.$1, none.$2), isFalse);
  });

  test('a source whose srcset has no candidate that parses is passed over', () {
    expect(
      urlOf(
        '<picture><source srcset="a.jpg 1b.jpg 2c.jpg 3840w">'
        '<img src="own.jpg"></picture>',
      ),
      'own.jpg',
    );
  });
}
