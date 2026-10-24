import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('integers past 2^53', () {
    test('products round to a double like IEEE does', () {
      expect(
        eval(
          'result = [123456789 * 987654321, 3037000500 * 3037000500, 3 ** 50].join()',
        ),
        "'121932631112635260,9223372037000250000,7.178979876918526e+23'",
      );
    });

    test('sums and differences round once they leave 53 bits', () {
      expect(
        eval('''
          var big = 9007199254740992, one = 1, neg = -9007199254740992;
          result = [(big + one) - big, (neg - one) - neg, big + big - big,
            9007199254740991 + 1, 9007199254740991 + 2, neg - 2].join();
        '''),
        "'0,0,9007199254740992,9007199254740992,9007199254740992,-9007199254740994'",
      );
    });

    test('increment and decrement stop at the edge of exact integers', () {
      expect(
        eval('''
          var up = 9007199254740991, down = -9007199254740991;
          up++; up++; down--; down--;
          var fixed = 9007199254740992; fixed++;
          result = [up - 9007199254740992, down + 9007199254740992, fixed - 9007199254740992].join();
        '''),
        "'0,0,0'",
      );
    });

    test('products at the boundaries of the exact and rounded ranges', () {
      expect(
        eval('''
          var two31 = 2147483648, m = -2147483648;
          result = [two31 * two31, m * m, two31 * 4194304, 94906265 * 94906267,
            Object.is(0 * -5, -0), Object.is(-3 * 0, -0), Object.is(0 * 5, 0),
            Object.is(-0 * 0, -0), 3 * 0.5, -2 * 1.5].join();
        '''),
        "'4611686018427388000,4611686018427388000,9007199254740992,9007199326062756,true,true,true,true,1.5,-3'",
      );
    });

    test('a linear congruential step keeps JavaScript rounding', () {
      expect(
        eval('result = (1103515245 * 2147483000 + 12345) % 2147483648'),
        '34188288',
      );
    });
  });

  group('Math', () {
    test('exact powers give exact logarithms', () {
      expect(
        eval(
          'result = [Math.log10(1000), Math.log10(1e-5), Math.log2(8), Math.cbrt(27), Math.cbrt(-8)].join()',
        ),
        "'3,-5,3,3,-2'",
      );
    });

    test('inverse hyperbolic functions exist', () {
      expect(
        eval(
          'result = [Math.asinh(0), Math.acosh(1), Math.atanh(0), Math.atanh(1), Math.acosh(0.5)].join()',
        ),
        "'0,0,0,Infinity,NaN'",
      );
    });

    test('fround and f16round round to the narrower format', () {
      expect(
        eval(
          'result = [Math.fround(5.05), Math.fround(5.5), Math.f16round(1.337), Math.f16round(65520)].join()',
        ),
        "'5.050000190734863,5.5,1.3369140625,Infinity'",
      );
    });

    test('signed zero in max and min', () {
      expect(
        eval(
          'result = [Object.is(Math.max(-0, 0), 0), Object.is(Math.min(0, -0), -0), Object.is(Math.max(0, -0), 0)].join()',
        ),
        "'true,true,true'",
      );
    });

    test('pow of one to an infinite exponent is NaN', () {
      expect(eval('result = Math.pow(1, Infinity)'), 'NaN');
    });

    test('Math and JSON carry their tags', () {
      expect(
        eval(
          'const t = x => Object.prototype.toString.call(x); result = [t(Math), t(JSON), t(1n), t(Symbol())].join()',
        ),
        "'[object Math],[object JSON],[object BigInt],[object Symbol]'",
      );
    });
  });

  group('toString with a radix', () {
    test('fractions stop once they identify the number, as V8 prints them', () {
      expect(
        eval(
          'result = [(0.1).toString(3), (0.5).toString(2), (-255.5).toString(16), (3.14159).toString(8), (0.1).toString(2), (123.456).toString(36)].join()',
        ),
        "'0.0022002200220022002200220022002201,0.1,-ff.8,3.11037476006703156,0.0001100110011001100110011001100110011001100110011001101,3f.gez4w97ry'",
      );
    });

    test('large integers in a power-of-two radix keep every digit', () {
      expect(
        eval(
          'result = [(2 ** 53 + 2).toString(16), (1e22).toString(16)].join()',
        ),
        "'20000000000002,21e19e0c9bab2400000'",
      );
    });
  });
}
