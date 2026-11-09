import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

List<double> _values(Affine m) => [m.a, m.b, m.c, m.d, m.e, m.f];

void main() {
  test('a transform attribute of plain numbers is read without the general '
      'parser, as the general parser reads it', () {
    const lists = [
      'translate(10 20)',
      'translate(10,20) rotate(45)',
      'rotate(18,0,-1)',
      'scale(-1,1)',
      'scale(31.5)',
      'matrix(1 0 0 1 -5.5e1 .5)',
      'skewX(30) skewY(-10)',
      'translate(-420,1470)rotate(-7)',
      'translate(10-5)',
      'rotate (90)',
      ' translate( 1 , 2 ) , scale( 2 ) ',
      '',
    ];
    for (final text in lists) {
      final before = Affine.generalParses;
      final quick = Affine.parseAttribute(text);
      expect(Affine.generalParses, before, reason: text);
      final general = Affine.parse(text.replaceAll(RegExp(r'\s+\('), '('));
      for (final (index, value) in _values(quick).indexed) {
        expect(value, closeTo(_values(general)[index], 1e-9), reason: text);
      }
    }
  });

  test('lists with units or functions plain numbers cannot give go to the '
      'general parser', () {
    for (final text in ['rotate(1turn)', 'translate(10px)', 'translateX(4)']) {
      final before = Affine.generalParses;
      Affine.parseAttribute(text);
      expect(Affine.generalParses, before + 1, reason: text);
    }
    expect(_values(Affine.parseAttribute('rotate(0.25turn)'))[1], 1);
  });

  test('angles and factors given as math functions turn and scale', () {
    // Basecamp tilts its hero stickers with
    // `rotate: calc(var(--tilt) + var(--away) * var(--spin) * var(--open))`,
    // which comes to -11deg in Chrome; it was read as 0.
    void same(String text, String plain) {
      final got = _values(Affine.parse(text));
      final want = _values(Affine.parse(plain));
      for (var index = 0; index < 6; index++) {
        expect(got[index], closeTo(want[index], 1e-9), reason: text);
      }
    }

    same('rotate(calc(-11deg + -1 * 6deg * 0))', 'rotate(-11deg)');
    same('rotate(calc(0.25turn - 45deg))', 'rotate(45deg)');
    same('skewX(calc(10deg * 2))', 'skewX(20deg)');
    same('scale(calc(1 + 0.5))', 'scale(1.5)');
    same('rotate(min(30deg, 20deg))', 'rotate(20deg)');
    // Angles in other units come out in degrees.
    same('rotate(calc(0.25turn))', 'rotate(90deg)');
    same('rotate(calc(1rad + 0deg))', 'rotate(1rad)');
    same('rotate(calc(100grad))', 'rotate(90deg)');
    same('rotate(calc(0.25turn + 10deg))', 'rotate(100deg)');
  });
}
