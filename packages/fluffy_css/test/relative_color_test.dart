import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

int _channelGap(int a, int b) {
  var gap = 0;
  for (final shift in const [24, 16, 8, 0]) {
    final difference = (((a >> shift) & 0xFF) - ((b >> shift) & 0xFF)).abs();
    if (difference > gap) gap = difference;
  }
  return gap;
}

void main() {
  test('rgb(from ...) reads and replaces the origin channels', () {
    expect(CssColor.parse('rgb(from #ff0000 r g b / 50%)'), 0x80FF0000);
    expect(CssColor.parse('rgb(from red calc(r / 2) g b)'), 0xFF800000);
    expect(CssColor.parse('rgb(from rgb(0 0 255 / 0.5) r g b)'), 0x800000FF);
    expect(CssColor.parse('rgb(from blue b g r / alpha)'), 0xFFFF0000);
    expect(CssColor.parse('rgb(from red 10 20 30)'), 0xFF0A141E);
    expect(
      CssColor.parse('rgba(from #00ff00 r g b / calc(alpha / 4))'),
      0x4000FF00,
    );
  });

  test('hsl and hwb from a color work in their own channels', () {
    expect(CssColor.parse('hsl(from red calc(h + 120) s l)'), 0xFF00FF00);
    expect(CssColor.parse('hsl(from #ff0000 h s 25%)'), 0xFF800000);
    expect(CssColor.parse('hsl(from red h s calc(l / 2))'), 0xFF800000);
    expect(CssColor.parse('hwb(from red h w b)'), 0xFFFF0000);
    expect(CssColor.parse('hwb(from red h 0 50)'), 0xFF800000);
  });

  test('oklch, oklab, lab and lch round trip their origin', () {
    for (final space in const ['oklch', 'oklab']) {
      final same = CssColor.parse(
        '$space(from #3366cc l ${switch (space) {
          'oklch' => 'c h',
          _ => 'a b',
        }})',
      );
      expect(_channelGap(same ?? 0, 0xFF3366CC), lessThanOrEqualTo(1));
    }
    expect(
      _channelGap(CssColor.parse('lab(from #3366cc l a b)') ?? 0, 0xFF3366CC),
      lessThanOrEqualTo(1),
    );
    expect(
      _channelGap(CssColor.parse('lch(from #3366cc l c h)') ?? 0, 0xFF3366CC),
      lessThanOrEqualTo(1),
    );
    final darker = CssColor.parse('oklch(from #3366cc calc(l - 0.2) c h)') ?? 0;
    expect((darker >> 16) & 0xFF, lessThan(0x33));
    // A channel below zero, as green's `a`, is read as a number in a sum.
    final shifted = CssColor.parse('oklab(from #00ff00 l calc(a * 2) b)');
    expect(shifted, isNotNull);
    expect(CssColor.parse('oklab(from #00ff00 l calc(a + a) b)'), shifted);
    expect(
      CssColor.parse('rgb(from red calc(r - 55) calc(g * 2) b)'),
      0xFFC80000,
    );
  });

  test('a relative colour reads a custom property for its origin', () {
    final doc = StyledDocument(
      '<p id="p">x</p>',
      extraCss:
          ':root { --c: #0000ff } #p { color: rgb(from var(--c) r g b / 50%);'
          ' background-color: hsl(from var(--c) calc(h - 240) s l) }',
    );
    expect(doc.styleOfId('p').color, 0x800000FF);
    expect(doc.styleOfId('p').backgroundColor, 0xFFFF0000);
  });

  test('a broken relative colour is no colour', () {
    expect(CssColor.parse('rgb(from nonsense r g b)'), isNull);
    expect(CssColor.parse('rgb(from red r g)'), isNull);
    expect(CssColor.parse('rgb(from red r g q)'), isNull);
  });
}
