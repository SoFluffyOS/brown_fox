import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

void main() {
  test('a color component past the range of numbers is held to it, as Chrome '
      'holds it, instead of throwing', () {
    expect(CssColor.parse('rgba(0, 1e99927, 0, 0)'), 0x0000FF00);
    expect(CssColor.parse('rgb(1e3864 -1e3864 0)'), 0xFFFF0000);
    expect(CssColor.parse('rgb(0 0 0 / 1e3864)'), 0xFF000000);
    expect(CssColor.parse('rgb(0% 1e3864% 0%)'), 0xFF00FF00);
    expect(CssColor.parse('hsl(1e3864 1e3864% 50%)'), isNotNull);
    expect(CssColor.parse('hwb(0 1e3864% 1e3864%)'), 0xFF808080);
  });

  test('NaN and Infinity are no numbers in a color, as in Chrome', () {
    expect(CssColor.parse('rgb(NaN, 0, 0)'), isNull);
    expect(CssColor.parse('rgb(Infinity 0 0)'), isNull);
    expect(CssColor.parse('hsl(NaN 50% 50%)'), isNull);
  });
}
