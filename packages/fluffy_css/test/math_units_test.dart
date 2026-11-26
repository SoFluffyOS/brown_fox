import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

void main() {
  test('a math expression tells which units it holds from one walk', () {
    const sum = MathSum(
      MathLinear(percent: 10),
      MathScale(
        MathFunction('max', [MathLinear(cqw: 1), MathLinear(lh: 2)]),
        2,
      ),
      1,
    );
    expect(sum.units, MathUnits.percent | MathUnits.container | MathUnits.lh);
    expect(sum.hasPercent, isTrue);
    expect(sum.usesContainerUnits, isTrue);
    expect(sum.usesLh, isTrue);
    expect(sum.usesCh, isFalse);
    expect(const MathLinear(ch: 1).usesCh, isTrue);
  });
}
