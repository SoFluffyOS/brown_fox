import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

List<int> codeOf(String function) =>
    Interpreter().compile(function, lazy: false).functions.single.code;

void main() {
  test('an operation with an integer literal is one instruction', () {
    for (final expression in const [
      'x + 1',
      'x - 7',
      'x & 255',
      '255 & x',
      'x | 0',
      '0 | x',
      '-1 ^ x',
      'x << 3',
      'x >> 2',
      'x >>> 0',
      'x % 4',
    ]) {
      final code = codeOf('function f(x) { return $expression; }');
      expect(code, contains(Op.binaryInt), reason: expression);
      expect(code, isNot(contains(Op.loadInt)), reason: expression);
    }
    // `+` is not commutative for strings, so a literal first stays apart.
    expect(
      codeOf('function f(x) { return 1 + x; }'),
      isNot(contains(Op.binaryInt)),
    );
  });

  test('agrees with the same operation on a variable', () {
    const pairs = [
      ['+', '5'],
      ['-', '5'],
      ['&', '255'],
      ['|', '0'],
      ['^', '-1'],
      ['<<', '3'],
      ['<<', '31'],
      ['>>', '2'],
      ['>>>', '0'],
      ['>>>', '28'],
      ['%', '3'],
      ['%', '-3'],
      ['%', '0'],
      ['+', '1073741823'],
      ['-', '-1073741824'],
    ];
    final checks = StringBuffer();
    for (final [op, literal] in pairs) {
      checks.write(
        'function (a) { var k = $literal; return [a $op $literal, a $op k]; },\n',
      );
      if (op == '&' || op == '|' || op == '^') {
        checks.write(
          'function (a) { var k = $literal; return [$literal $op a, k $op a]; },\n',
        );
      }
    }
    expect(
      run(
        '''
        var s = ''; s += 'ab';
        var log = [];
        var counted = {valueOf: function () { log.push('v'); return 6; }};
        var values = [0, -0, 1, -1, 7, -7, 2147483647, -2147483648, 2147483648,
          4294967295, 1e15, 2 ** 53, -(2 ** 53), 1.5, -2.5, NaN, Infinity, '3',
          'x', '', null, undefined, true, {}, [5], 10n, s, counted];
        var checks = [$checks];
        var bad = [];
        function show(r) { return typeof r + ':' + (Object.is(r, -0) ? '-0' : String(r)); }
        for (var c = 0; c < checks.length; c++)
          for (var v = 0; v < values.length; v++) {
            var got;
            try { got = checks[c](values[v]).map(show); } catch (e) { got = [e.name, e.name]; }
            if (got[0] !== got[1]) bad.push(c + '/' + v + ' ' + got.join(' vs '));
          }
        result = bad.length + ' ' + bad.slice(0, 3).join('; ') + ' ' + log.length;''',
      ),
      // Every check converts the counted object twice, once per form.
      '0  ${2 * (pairs.length + 3)}',
    );
  });

  test('a bit reversing table loop stays quick', () {
    // fflate builds this table when its module loads, as mdn's pages do.
    final js = JsHarness();
    final watch = Stopwatch()..start();
    final value = js.run('''
      var d = new Uint16Array(32768);
      for (var v = 0; v < 32768; ++v) {
        var g = (43690 & v) >> 1 | (21845 & v) << 1;
        g = (61680 & (g = (52428 & g) >> 2 | (13107 & g) << 2)) >> 4 | (3855 & g) << 4;
        d[v] = ((65280 & g) >> 8 | (255 & g) << 8) >> 1;
      }
      result = d[1] + d[32767];''');
    final ms = watch.elapsedMicroseconds / 1000;
    expect(value, 16384 + 32767);
    // ignore: avoid_print
    print('32k bit reversals: ${ms.toStringAsFixed(0)} ms');
    expect(ms, lessThan(400));
  });
}
