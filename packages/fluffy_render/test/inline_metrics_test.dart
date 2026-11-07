import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The test font is Ahem: ascent 0.8 em, descent 0.2 em and no line gap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FluffyDocument document;

  InlineMetrics metricsOf() => document.layout.text.freshBoxes;

  ComputedStyle styled(String css) {
    document = layoutHtml('<!DOCTYPE html><p id="p" style="$css">x</p>');
    return document.layout.style(document.byId('p'));
  }

  test('ascent and descent round each to whole pixels', () {
    // 16 * 0.8 = 12.8 and 16 * 0.2 = 3.2.
    final style = styled('font-size: 16px');
    final font = metricsOf().font(style);
    expect(font.ascent, 13);
    expect(font.descent, 3);
    expect(font.lineGap, 0);
  });

  test('the half of the leading above rounds down to a whole pixel', () {
    // Line height 22.5 over text 13 + 3: leading 6.5, 3 above, 3.5 below.
    final style = styled('font-size: 16px; line-height: 22.5px');
    final box = metricsOf().box(style);
    expect(box.ascent, 16);
    expect(box.descent, 6.5);
  });

  test('a negative leading rounds its upper half down too', () {
    // Line height 3 over text 16: leading -13, -7 above, -6 below.
    final style = styled('font-size: 16px; line-height: 3px');
    final box = metricsOf().box(style);
    expect(box.ascent, 6);
    expect(box.descent, -3);
  });

  test('a number line height keeps sixty-fourths, cut toward zero', () {
    // 14 * 1.42857 = 19.99998, which is 19 + 63/64 in layout units.
    final bootstrap = styled('font-size: 14px; line-height: 1.42857');
    expect(metricsOf().lineHeight(bootstrap), 19 + 63 / 64);
    final half = styled('font-size: 15px; line-height: 1.5');
    expect(metricsOf().lineHeight(half), 22.5);
  });

  test('a number line height is multiplied in single precision, as in '
      'Chrome', () {
    // 14 * 1.5714285 is 21.999999 in double precision, 22 in single
    // (MediaWiki's line height of content, checked with Chrome).
    final vector = styled('font-size: 14px; line-height: 1.5714285');
    expect(metricsOf().lineHeight(vector), 22);
  });

  test('a length line height rounds to the nearest sixty-fourth', () {
    // 19.2 is 1228.8 sixty-fourths, 19.19 is 1228.16; 120% of 16px and
    // 1.1em of 21.3px are lengths too (checked with Chrome).
    expect(metricsOf().lineHeight(styled('line-height: 19.2px')), 1229 / 64);
    expect(metricsOf().lineHeight(styled('line-height: 19.19px')), 1228 / 64);
    expect(
      metricsOf().lineHeight(styled('font-size: 16px; line-height: 120%')),
      1229 / 64,
    );
    expect(
      metricsOf().lineHeight(styled('font-size: 21.3px; line-height: 1.1em')),
      1500 / 64,
    );
  });

  test('normal is the rounded ascent, descent and gap', () {
    // 1.5 * 0.8 = 1.2 rounds to 1 and 1.5 * 0.2 = 0.3 to 0.
    final tiny = styled('font-size: 1.5px');
    expect(metricsOf().lineHeight(tiny), 1);
    final twenty = styled('font-size: 20px');
    expect(metricsOf().lineHeight(twenty), 20);
  });

  test('no font size, no box', () {
    final style = styled('font-size: 0');
    final box = metricsOf().box(style);
    expect(box.ascent, 0);
    expect(box.descent, 0);
  });
}
