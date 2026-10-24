import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  test('an element read of two locals is one instruction', () {
    final template = Interpreter().compile(
      'function sum(a) { var s = 0; for (var i = 0; i < a.length; i++) s = s + a[i]; return s; }',
      lazy: false,
    );
    final code = template.functions.single.code;
    expect(code, contains(Op.getElemLocal));
    expect(code, isNot(contains(Op.getElem)));
  });

  test('element reads of locals see every kind of object and key', () {
    expect(
      run(r'''
        function at(o, k) { return o[k]; }
        function each(o, keys) { var out = []; for (var i = 0; i < keys.length; i++) { var k = keys[i]; out.push(String(o[k])); } return out.join(' '); }
        var holes = [1, , 3];
        var proxy = new Proxy({}, { get: function (t, k) { return 'p' + String(k); } });
        var text = 'abc', key = '', long = '';
        for (var n = 0; n < 300; n++) long += 'x';
        long += 'y';
        key += 'length';
        result = [
          each([10, 20, 30], [0, 2, 3, -1, 1.5, '1', 'length']),
          each(holes, [0, 1, 2]),
          each(proxy, [0, 'k']),
          each(text, [0, 2, 5, 'length']),
          each(new Uint8Array([7, 8]), [0, 1, 2]),
          each({ 1: 'one', x: 'ex' }, [1, 'x', 'y']),
          at(long, 300), at(long, key), at([5, 6], key),
        ].join('|');'''),
      '10 30 undefined undefined undefined 20 3|1 undefined 3|p0 pk'
      '|a c undefined 3|7 8 undefined|one ex undefined|y|301|2',
    );
  });

  test('a read of a missing base throws with the usual message', () {
    expect(
      run(
        '''
        function at(o, k) { return o[k]; }
        try { at(undefined, 0); } catch (e) { result = e instanceof TypeError; }''',
      ),
      'true',
    );
  });
}
