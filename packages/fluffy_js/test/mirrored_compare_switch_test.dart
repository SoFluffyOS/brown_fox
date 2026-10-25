import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

List<int> codeOf(String function) =>
    Interpreter().compile(function, lazy: false).functions.single.code;

void main() {
  group('comparisons written constant first', () {
    test('compare a constant with a local in one instruction', () {
      final code = codeOf(
        'function f(x) { if (null !== x) return 1; if (0 === x) return 2; '
        'if ("function" == typeof x) return 3; if (typeof x !== "object") '
        'return 4; return 5; }',
      );
      expect(code.first, Op.jumpCmpLocal);
      // Four fused compares of five words, five returns of a number and the
      // return at the end.
      expect(code.length, 4 * 5 + 5 * 4 + 2);
    });

    test('agree with the value the comparison yields', () {
      const constants = [
        'null',
        'undefined',
        "'a'",
        "'10'",
        "'function'",
        "'object'",
        '0',
        '-0',
        '1.5',
        '3',
        'NaN',
        'true',
      ];
      final checks = StringBuffer();
      for (final constant in constants) {
        for (final op in const [
          '==',
          '!=',
          '===',
          '!==',
          '<',
          '<=',
          '>',
          '>=',
        ]) {
          checks.write(
            'function (x) { var b = $constant $op x, r = 0; '
            'if ($constant $op x) r = 1; return r === (b ? 1 : 0) ? 0 : 1; },\n'
            'function (x) { var b = $constant $op typeof x, r = 0; '
            'if ($constant $op typeof x) r = 1; return r === (b ? 1 : 0) ? 0 : 1; },\n'
            'function (x) { var b = typeof x $op $constant, r = 0; '
            'if (typeof x $op $constant) r = 1; return r === (b ? 1 : 0) ? 0 : 1; },\n',
          );
        }
      }
      expect(
        run('''
          var s = ''; s += 'a';
          var values = [null, undefined, 'a', '', '10', s, 0, -0, 1.5, 3, 10, NaN, true, false, {}, [], [3], 2n, function () {}];
          var checks = [$checks];
          var bad = 0, total = 0;
          for (var c = 0; c < checks.length; c++)
            for (var v = 0; v < values.length; v++) {
              total++;
              bad += checks[c](values[v]);
            }
          result = bad + '/' + total;'''),
        '0/${constants.length * 8 * 3 * 19}',
      );
    });
  });

  group('switch over literal cases', () {
    test('finds the case with one instruction', () {
      final code = codeOf(
        'function f(x) { switch (x) { case 1: return "a"; case 2: '
        'return "b"; case 4: return "c"; } return "d"; }',
      );
      expect(code, contains(Op.switchJump));
      expect(code, isNot(contains(Op.jumpCmpLocal)));
      final strings = codeOf(
        'function f(x) { switch (x) { case "a": return 1; case "b": '
        'return 2; case "c": return 3; } return 4; }',
      );
      expect(strings, contains(Op.switchJump));
    });

    test('keeps the order, fallthrough and default of a test per case', () {
      expect(
        run('''
          function t(x) {
            var r = '';
            switch (x) {
              case 0: r += 'zero';
              case 1: r += 'one'; break;
              case 3: r += 'three'; break;
              case 3: r += 'dup'; break;
              default: r += 'def';
              case -2: r += 'm2'; break;
              case 7: { let y = 5; r += 'seven' + y; break; }
            }
            return r;
          }
          result = [0, 1, 2, 3, -2, 7, 3.0, 6 / 2, -0, '1', NaN, null,
            1e300, Infinity, {}, 1.5].map(t).join(' ');'''),
        'zeroone one defm2 three m2 seven5 three three zeroone defm2 defm2 '
        'defm2 defm2 defm2 defm2 defm2',
      );
    });

    test('matches strings, ropes included, and nothing else', () {
      expect(
        run(
          '''
          function s(x) {
            switch (x) {
              case 'a': return 'A';
              case 'b': return 'B';
              case '': return 'empty';
              case 'a': return 'dup';
            }
            return 'none';
          }
          var rope = ''; rope += 'b';
          var boxed = new String('a');
          result = ['a', 'b', '', rope, 'c', 1, null, boxed, undefined].map(s).join(' ');''',
        ),
        'A B empty B none none none none none',
      );
    });

    test('runs break and continue in loops and nests', () {
      expect(
        run('''
          var out = [];
          for (var i = 0; i < 5; i++) {
            switch (i) {
              case 1: out.push('one'); continue;
              case 2:
                switch ('x' + i) { case 'x2': out.push('in'); break; case 'y': case 'z': out.push('no'); }
                out.push('two');
                break;
              case 3: out.push('three'); break;
            }
            out.push(i);
          }
          result = out.join(',');'''),
        '0,one,in,two,2,three,3,4',
      );
    });

    test(
      'keeps lexical declarations of the cases in their dead zone and hoists functions',
      () {
        expect(
          run('''
          function f(x) {
            switch (x) {
              case 1: let a = () => b; let b = 1; return a();
              case 2: try { return b; } catch (e) { return e.name; }
              case 3: var h = 2; return h + typeof g;
              case 4: function g() {} return typeof g;
            }
            return 'n';
          }
          result = [1, 2, 3, 4, 5].map(f).join(' ');'''),
          '1 ReferenceError 2function function n',
        );
      },
    );

    test('far apart or mixed cases keep testing each in turn', () {
      final sparse = codeOf(
        'function f(x) { switch (x) { case 1: return 1; case 5000: '
        'return 2; case 9: return 3; } }',
      );
      expect(sparse, isNot(contains(Op.switchJump)));
      final mixed = codeOf(
        'function f(x) { switch (x) { case 1: return 1; case "1": '
        'return 2; case 9: return 3; } }',
      );
      expect(mixed, isNot(contains(Op.switchJump)));
      expect(
        run('''
          function f(x) { switch (x) { case 1: return 'a'; case 5000: return 'b'; case '1': return 'c'; } return 'd'; }
          result = [1, 5000, '1', 2].map(f).join('');'''),
        'abcd',
      );
    });
  });
}
