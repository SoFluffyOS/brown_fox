import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

List<int> codeOf(String function) =>
    Interpreter().compile(function, lazy: false).functions.single.code;

void main() {
  test('minified true, false and undefined load as constants', () {
    for (final expression in const ['!0', '!1', 'void 0', 'void "x"']) {
      final code = codeOf('function f() { return $expression; }');
      expect(code, isNot(contains(Op.not)), reason: expression);
      expect(code, isNot(contains(Op.voidOp)), reason: expression);
      expect(code, isNot(contains(Op.loadInt)), reason: expression);
    }
  });

  test('they keep their values', () {
    expect(
      run(
        'result = [!0, !1, !0.5, !-0, !0.0, !2e9, void 0, void "x", '
        'typeof void 0, void 0 === undefined, !0 === true, !1 === false]'
        '.join();',
      ),
      'true,false,false,true,true,false,,,undefined,true,true,true',
    );
  });

  test('void still evaluates an operand with effects', () {
    expect(
      run('var n = 0; var v = void n++; result = [n, typeof v].join();'),
      '1,undefined',
    );
  });
}
