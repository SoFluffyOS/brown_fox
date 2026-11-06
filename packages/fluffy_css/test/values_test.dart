import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

void main() {
  group('CssColor', () {
    test('legacy rgb() does not mix numbers and percentages', () {
      expect(CssColor.parse('rgba(0, 50%, 0, 0.5)'), isNull);
      expect(CssColor.parse('rgb(0%, 50%, 0%)'), 0xFF008000);
      expect(CssColor.parse('rgb(0 50% 0)'), 0xFF008000);
    });

    test('parses hex, named and functional colors', () {
      expect(CssColor.parse('#fff'), 0xFFFFFFFF);
      expect(CssColor.parse('#E06634'), 0xFFE06634);
      expect(CssColor.parse('#11223344'), 0x44112233);
      expect(CssColor.parse('#1234'), 0x44112233);
      expect(CssColor.parse('red'), 0xFFFF0000);
      expect(CssColor.parse('RebeccaPurple'), 0xFF663399);
      expect(CssColor.parse('transparent'), 0x00000000);
      expect(CssColor.parse('rgb(255, 0, 128)'), 0xFFFF0080);
      expect(CssColor.parse('rgb(255 0 128 / 50%)'), 0x80FF0080);
      expect(CssColor.parse('rgba(0,0,0,0.5)'), 0x80000000);
      expect(CssColor.parse('hsl(120, 100%, 50%)'), 0xFF00FF00);
      expect(CssColor.parse('hsl(0 0% 100%)'), 0xFFFFFFFF);
      expect(CssColor.parse('hwb(120 0% 0%)'), 0xFF00FF00);
      expect(CssColor.parse('light-dark(#eee, #222)'), 0xFFEEEEEE);
      expect(CssColor.parse('light-dark(rgb(1, 2, 3), #222)'), 0xFF010203);
      expect(CssColor.parse('color-mix(in srgb, #000 50%, #fff)'), 0xFF808080);
      expect(CssColor.parse('color-mix(in srgb, red, blue)'), 0xFF800080);
      // Mixing with transparent keeps the hue and lowers only the alpha.
      expect(
        CssColor.parse('color-mix(in oklab, #fff 10%, transparent)'),
        0x1AFFFFFF,
      );
      expect(
        CssColor.parse('color-mix(in srgb, #ff0000 50%, transparent)'),
        0x80FF0000,
      );
    });

    test('rejects nonsense', () {
      expect(CssColor.parse('#12'), isNull);
      expect(CssColor.parse('#ggg'), isNull);
      expect(CssColor.parse('notacolor'), isNull);
      expect(CssColor.parse('rgb(1,2)'), isNull);
      expect(CssColor.parse(''), isNull);
    });
  });

  group('ValueParser.length', () {
    test('parses units into linear coefficients', () {
      expect(ValueParser.length('12px')?.px, 12);
      expect(ValueParser.length('50%')?.percent, 50);
      expect(ValueParser.length('1.5em')?.em, 1.5);
      expect(ValueParser.length('2rem')?.rem, 2);
      expect(ValueParser.length('10vw')?.vw, 10);
      expect(ValueParser.length('12pt')?.px, closeTo(16, 1e-9));
      expect(ValueParser.length('1in')?.px, 96);
      expect(ValueParser.length('0')?.px, 0);
      expect(ValueParser.length('-4px')?.px, -4);
    });

    test('rejects unitless non-zero and unknown units', () {
      expect(ValueParser.length('12'), isNull);
      expect(ValueParser.length('12furlongs'), isNull);
      expect(ValueParser.length('red'), isNull);
    });

    test('calc mixes percent and pixels', () {
      final value = ValueParser.length('calc(100% - 20px)');
      expect(value?.percent, 100);
      expect(value?.px, -20);
      final nested = ValueParser.length('calc((1em + 4px) * 2)');
      expect(nested?.em, 2);
      expect(nested?.px, 8);
      expect(ValueParser.length('calc(10px / 4)')?.px, 2.5);
      expect(ValueParser.length('calc(2 * 3px + 1rem)')?.rem, 1);
      // Dividing by zero is infinity, clamped as calc(infinity * 1px) is.
      expect(ValueParser.length('calc(10px / 0)')?.px, 33554400);
    });

    test('calc written over lines takes the line breaks for spaces', () {
      final value = ValueParser.length('calc(\n\t(50%) -\n\t10px\n)');
      expect(value?.percent, 50);
      expect(value?.px, -10);
    });

    test('calc rejects invalid expressions', () {
      expect(ValueParser.length('calc(10px * 2px)'), isNull);
      expect(ValueParser.length('calc(10px + 2)'), isNull);
      expect(ValueParser.length('calc(1 + 2)'), isNull);
      expect(ValueParser.length('calc(10px +)'), isNull);
    });
  });

  group('ValueParser.tokens', () {
    test('splits on whitespace but keeps functions whole', () {
      expect(ValueParser.tokens('1px solid rgb(0, 0, 0)'), [
        '1px',
        'solid',
        'rgb(0, 0, 0)',
      ]);
      expect(ValueParser.tokens('12px/1.5 "A B", serif'), [
        '12px',
        '/',
        '1.5',
        '"A B"',
        ',',
        'serif',
      ]);
      expect(ValueParser.tokens('  a   b '), ['a', 'b']);
    });
  });

  group('property table', () {
    test('ids match names', () {
      expect(PropertyTable.infos[Prop.display].name, 'display');
      expect(PropertyTable.infos[Prop.marginLeft].name, 'margin-left');
      expect(
        PropertyTable.infos[Prop.borderBottomRightRadius].name,
        'border-bottom-right-radius',
      );
      expect(PropertyTable.infos[Prop.textOverflow].name, 'text-overflow');
      expect(PropertyTable.infos[Prop.borderCollapse].name, 'border-collapse');
      expect(PropertyTable.infos.length, Prop.count);
      for (var id = 0; id < Prop.count; id++) {
        expect(PropertyTable.idOf(PropertyTable.infos[id].name), id);
      }
    });
  });

  group('perceptual colors', () {
    int channel(int argb, int shift) => (argb >> shift) & 0xFF;

    void expectNear(String text, int red, int green, int blue) {
      final value = CssColor.parse(text);
      expect(value, isNotNull, reason: text);
      expect(channel(value!, 16), closeTo(red, 2), reason: '$text red');
      expect(channel(value, 8), closeTo(green, 2), reason: '$text green');
      expect(channel(value, 0), closeTo(blue, 2), reason: '$text blue');
    }

    test('oklch and oklab', () {
      expectNear('oklch(62.8% 0.2577 29.23deg)', 255, 0, 0);
      expectNear('oklch(100% 0 0)', 255, 255, 255);
      expectNear('oklab(0 0 0)', 0, 0, 0);
      expectNear('oklab(97% 0 0)', 245, 245, 245);
      expect(CssColor.parse('oklch(50% 0.1 120 / 50%)')! >> 24, 128);
    });

    test('lab and lch', () {
      expectNear('lab(54.29% 80.8 69.89)', 255, 0, 0);
      expectNear('lch(54.29% 106.8 40.85)', 255, 0, 0);
      expectNear('lab(100% 0 0)', 255, 255, 255);
    });

    test('the color function', () {
      expectNear('color(srgb 1 0.5 0)', 255, 128, 0);
      expectNear('color(srgb-linear 1 1 1)', 255, 255, 255);
      expectNear('color(display-p3 1 1 1)', 255, 255, 255);
      expect(CssColor.parse('color(rec2020 1 0 0)'), isNull);
    });
  });
}
