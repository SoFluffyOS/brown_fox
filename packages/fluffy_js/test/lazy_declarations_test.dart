import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Runs [source] with every function body left unparsed until first called,
/// and again with every body parsed up front, and checks both give
/// [expected].
void both(String source, String expected) {
  String run(int threshold) {
    final js = JsHarness();
    js.vm.lazyBodyThreshold = threshold;
    // Every loop below ends by itself; the budget only bounds a mistake.
    js.vm.fuel = 100000;
    return '${js.run(source)}';
  }

  expect(run(0), expected, reason: 'lazy');
  expect(run(1 << 30), expected, reason: 'eager');
}

void main() {
  group('a skipped body that declares a name for itself', () {
    test('leaves the outer variables of those names plain locals', () {
      const source = '''
        function outer() {
          var v = 0, g = 0, total = 0;
          for (v = 0; v < 8; v++) { g = v * 2; total += g; }
          var inner = function (e) { var v = e, g = [v]; for (var i = 0; i < 2; i++) g.push(i); return g; };
          return [total, inner];
        }''';
      List<int> codeOf({required bool lazy}) {
        final vm = Interpreter()..lazyBodyThreshold = 0;
        return (vm.compile(source, lazy: lazy).functions.single
              ..ensureCompiled())
            .code;
      }

      // Compiled eagerly the resolver sees that `inner` declares its own.
      expect(codeOf(lazy: true), codeOf(lazy: false));
    });

    test('still sees outer variables wherever it does not', () {
      both(
        '''
        var out = [];
        (function () {
          var x = 'outer', y = 'outer', z = 'outer', w = 'outer', u = 'outer';
          var nested = function () { var x = 'nested'; function deeper() { var y = 'deep'; return y; } return x + deeper() + y; };
          var method = { if(a) { var z = 'method'; return z; }, with(a) { var w = 'method'; return w; }, for(a) { var u = 'm'; return u; } };
          class C { with() { var x = 'class'; return x; } static { var y = 'static'; } if() { var z = 'c'; return z; } }
          var arrow = () => { var w = 'arrow'; return w; };
          var reader = function () {
            // Only the inner functions above declare these; this reads the outer ones.
            var own = 1;
            return [x, y, z, w, u, nested(), method.if(), method.with(), method.for(), new C().with(), new C().if(), arrow()].join();
          };
          out.push(reader());
          x = 'changed';
          out.push(reader().split(',')[0]);
        })();
        result = out.join('|');''',
        'outer,outer,outer,outer,outer,nesteddeepouter,method,method,m,'
            'class,c,arrow|changed',
      );
    });

    test('keeps names the scan cannot be sure of captured', () {
      both(
        '''
        var out = [];
        (function () {
          var a = 'outer', b = 'outer', c = 'outer', d = 'outer', e = 'outer', f = 'outer';
          var reader = function (k) {
            // An assignment after a newline, not a declaration.
            var one = 1
            b = 'set', c = 'set'
            try { throw 0 } catch (d) { var q = d }
            switch (k) { case 0: var r = 1; break; }
            label: { var s = 2 }
            var { e: renamed } = { e: 1 }, [g] = [1];
            for (var t in { p: 1 }) {}
            return [a, b, c, d, e, f, typeof q, typeof r, typeof s, renamed, g, t].join();
          };
          out.push(reader(0), [a, b, c, d, e].join());
        })();
        result = out.join('|');''',
        'outer,set,set,outer,outer,outer,number,number,number,1,1,p|outer,set,set,outer,outer',
      );
    });

    test('declarations in blocks, heads and initializers count', () {
      both(
        '''
        var out = [];
        (function () {
          var a = 'outer', b = 'outer', c = 'outer', d = 'outer', f2 = 'outer';
          var reader = function () {
            if (true) { var a = 'if'; }
            for (var b = 'for', n = 0; n < 1; n++) {}
            while (c) {} { var c = 'block'; }
            var f = function () { var d = 'fn'; return d; }, f2 = f();
            do { var e = 'do'; } while (false);
            return [a, b, c, d, f2, e].join();
          };
          out.push(reader(), [a, b, c, d, f2].join());
        })();
        result = out.join('|');''',
        'if,for,block,outer,fn,do|outer,outer,outer,outer,outer',
      );
    });

    test('parameters hide outer names, default values do not', () {
      both(
        '''
        var out = [];
        (function () {
          var p = 'outer', q = 'outer', r = 'outer';
          var reader = function (p, q = r, { s = p } = {}) {
            // r is read from the default value before the body's own r exists.
            var r = 'body';
            return [p, q, s, r].join();
          };
          out.push(reader('arg'), [p, q, r].join());
          r = 'later';
          out.push(reader('again'));
        })();
        result = out.join('|');''',
        'arg,outer,arg,body|outer,outer,outer|again,later,again,body',
      );
    });
  });
}
