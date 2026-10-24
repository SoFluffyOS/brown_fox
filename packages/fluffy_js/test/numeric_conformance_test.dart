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
}
