import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('locals that += adds to', () {
    test('numbers stepped with += compare in one fused instruction', () {
      final template = Interpreter().compile(
        'function find(a, x, step) { for (var i = 0; i >= 0 && i < a.length; i += step) { if (a[i] === x) return i; } return -1; }',
        lazy: false,
      );
      final code = template.functions.single.code;
      expect(code, contains(Op.jumpCmpLocal));
      expect(code, isNot(contains(Op.loadSpecial)));
      expect(
        run(
          '''
          function find(a, x, step) { for (var i = 0; i >= 0 && i < a.length; i += step) { if (a[i] === x) return i; } return -1; }
          var a = [5, 6, 7, 8, 9];
          result = [find(a, 8, 1), find(a, 9, 2), find(a, 6, 2), find(a, 4, 1)].join();''',
        ),
        '3,4,-1,-1',
      );
    });

    test('strings built with += compare, return and pass as plain strings', () {
      expect(
        run('''
          function build(n) { var s = '', t = ''; for (var i = 0; i < n; i++) { s += 'ab'; t += 'a'; t += 'b'; } return [s, t]; }
          function check() {
          var out = [];
          for (var n = 0; n < 4; n++) {
            var s = '', t = 'abab';
            for (var i = 0; i < n; i++) s += 'ab';
            out.push(s === t, s == t, s < t, s >= t, s !== 'x', typeof s, s.length);
            var u = 'zz';
            u += s;
            if (u > s) out.push('gt');
            var pair = build(n);
            out.push(pair[0] === pair[1]);
            // Long enough for += to build ropes.
            var p = 'a'.repeat(300), q = 'a'.repeat(300);
            p += 'b'; q += 'b';
            if (p === q) out.push('same');
            q += 'c';
            if (p < q && q >= p && p != q) out.push('ordered');
          }
          return out;
          }
          var out = check();
          function last() { var r = ''; for (var i = 0; i < 3; i++) r += i; return r; }
          out.push(last(), typeof last(), last() === '012');
          result = out.join();'''),
        [
          'false,false,true,false,true,string,0,gt,true,same,ordered',
          'false,false,true,false,true,string,2,gt,true,same,ordered',
          'true,true,false,true,true,string,4,gt,true,same,ordered',
          'false,false,false,true,true,string,6,gt,true,same,ordered',
          '012,string,true',
        ].join(','),
      );
    });
  });
}
