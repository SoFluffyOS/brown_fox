import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

String icon(int size) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="$size" height="$size">'
    '<rect width="$size" height="$size" fill="red"/></svg>';

void main() {
  group('SvgCache', () {
    test('the same text with the same fonts is parsed once', () {
      final cache = SvgCache();
      const fonts = PlatformSvgFonts(sansSerif: 'Ahem');
      final first = cache.parse(icon(12), fonts: fonts);
      final again = cache.parse(icon(12), fonts: fonts);
      expect(first, isNotNull);
      expect(identical(first, again), isTrue);
      expect([cache.hits, cache.misses], [1, 1]);
      expect(again?.width, 12);
    });

    test('other fonts or other text parse again', () {
      final cache = SvgCache();
      const fonts = PlatformSvgFonts(sansSerif: 'Ahem');
      final first = cache.parse(icon(12), fonts: fonts);
      final otherFonts = cache.parse(icon(12), fonts: const PlatformSvgFonts());
      final otherText = cache.parse(icon(14), fonts: fonts);
      expect(identical(first, otherFonts), isFalse);
      expect(otherText?.width, 14);
      expect(cache.misses, 3);
    });

    test('text without an svg element is not kept', () {
      final cache = SvgCache();
      expect(
        cache.parse('<p>not a picture</p>', fonts: const PlatformSvgFonts()),
        isNull,
      );
      expect(cache.length, 0);
    });

    test('keeps at most its count and characters, oldest first', () {
      const fonts = PlatformSvgFonts(sansSerif: 'Ahem');
      final byCount = SvgCache(maxEntries: 2);
      for (final size in [1, 2, 3]) {
        byCount.parse(icon(size), fonts: fonts);
      }
      expect(byCount.length, 2);
      byCount.parse(icon(1), fonts: fonts);
      expect(byCount.misses, 4);
      final byChars = SvgCache(maxChars: icon(10).length * 4);
      for (final size in [10, 11, 12, 13, 14]) {
        byChars.parse(icon(size), fonts: fonts);
      }
      expect(byChars.length, 4);
    });
  });
}
