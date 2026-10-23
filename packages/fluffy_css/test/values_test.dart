import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

void main() {
  group('CssColor', () {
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
    });

    test('calc rejects invalid expressions', () {
      expect(ValueParser.length('calc(10px * 2px)'), isNull);
      expect(ValueParser.length('calc(10px + 2)'), isNull);
      expect(ValueParser.length('calc(10px / 0)'), isNull);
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
}
