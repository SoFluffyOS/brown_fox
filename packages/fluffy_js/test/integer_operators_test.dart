import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('division, remainder and shifts', () {
    test('results keep the sign of zero and the range of 32 bits', () {
      expect(
        run('''
          var v = [7 / 2, 8 / 2, -8 / 2, 1 / 0, -1 / 0, 0 / 0, 5 % 3, -5 % 3, 5 % -3, -6 % 3, 5.5 % 2, 5 % 0,
            1 << 31, 1 << 32, -1 >>> 0, -1 >> 1, 2147483648 >> 0, 4294967297 >>> 0, 1 << -1, 5 >> 33, '8' / '2', 2 ** 3];
          result = v.map(x => Object.is(x, -0) ? '-0' : String(x)).join();'''),
        '3.5,4,-4,Infinity,-Infinity,NaN,2,-2,2,-0,1.5,NaN,-2147483648,1,4294967295,-1,-2147483648,1,-2147483648,2,4,8',
      );
    });

    test(
      'operands that are not small integers fall back to the general rule',
      () {
        expect(
          run('''
          var big = 2 ** 40;
          var v = [big / 3, big % 7, big << 1, big >> 1, big >>> 1, 1.9 << 1, 3.7 % 2, -0 / 5, 2n / 3n, 7n % 4n, 1n << 3n];
          result = v.map(x => Object.is(x, -0) ? '-0' : String(x)).join();'''),
          '366503875925.3333,2,0,0,0,2,1.7000000000000002,-0,0,3,8',
        );
      },
    );
  });
}
