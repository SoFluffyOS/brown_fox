import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  test('a local compared with a constant jumps in one instruction', () {
    final template = Interpreter().compile(
      'function f(x) { if (x == null) return 1; if (x === "a") return 2; if (x !== undefined) return 3; return 4; }',
      lazy: false,
    );
    final code = template.functions.single.code;
    // Operands can hold any number, so only the opening instruction and the
    // length are certain: three fused compares and four returns.
    expect(code.first, Op.jumpCmpLocal);
    expect(code.length, 3 * 5 + 4 * 4 + 2);
  });

  test('every comparison with a constant agrees with the value it yields', () {
    const constants = [
      'null',
      'undefined',
      "'a'",
      "''",
      "'10'",
      '0',
      '-0',
      '1.5',
      'NaN',
      '1e21',
      'true',
    ];
    final checks = StringBuffer();
    for (final constant in constants) {
      for (final op in const ['==', '!=', '===', '!==', '<', '<=', '>', '>=']) {
        checks.write(
          'function (x) { var r = 0; if (x $op $constant) r = 1; return r === (x $op $constant ? 1 : 0) ? 0 : 1; },\n',
        );
        checks.write(
          'function (x) { var n = 0; while (!(x $op $constant) && n < 1) n++; return n === (x $op $constant ? 0 : 1) ? 0 : 1; },\n',
        );
      }
    }
    expect(
      run('''
        var values = [null, undefined, 'a', '', '10', 'b', 0, -0, 1.5, 10, NaN, 1e21, true, false, {}, [], [10], 2n, Symbol.iterator];
        var checks = [$checks];
        var bad = 0, total = 0;
        for (var c = 0; c < checks.length; c++)
          for (var v = 0; v < values.length; v++) {
            total++;
            try { bad += checks[c](values[v]); } catch (e) { if (typeof values[v] !== 'symbol') bad++; }
          }
        result = bad + '/' + total;'''),
      '0/${constants.length * 8 * 2 * 19}',
    );
  });
}
