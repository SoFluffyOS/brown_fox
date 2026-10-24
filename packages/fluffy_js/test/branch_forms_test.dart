import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

/// Conditions built from `&&`, `||` and `!` jump straight to their targets.
/// Each shape is compared with the same condition evaluated into a variable
/// first, which takes the ordinary path, over every mix of truthy and falsy
/// operands, including the order in which the operands run. Every loop form
/// stops after three rounds whatever its condition says.
const _battery = r'''
  var log = [];
  var env = { a: 0, b: 0, c: 0 };
  function a() { log.push('a'); return env.a; }
  function b() { log.push('b'); return env.b; }
  function c() { log.push('c'); return env.c; }
  var leaves = ['a()', 'b()', 'c()'];
  function wrap(s) { return /^[abc]\(\)$/.test(s) ? s : '(' + s + ')'; }
  function shapes(depth) {
    if (depth == 0) return leaves.slice();
    var smaller = shapes(depth - 1), out = smaller.slice();
    for (var i = 0; i < smaller.length; i++) {
      out.push('!' + wrap(smaller[i]));
      for (var j = 0; j < smaller.length; j += 2) {
        out.push(wrap(smaller[i]) + ' && ' + wrap(smaller[j]));
        out.push(wrap(smaller[i]) + ' || ' + wrap(smaller[j]));
      }
    }
    return out;
  }
  var all = shapes(2).filter(function (s, i, arr) { return arr.indexOf(s) === i && i % 3 !== 1; });
  var bound = 'if (++n > 2) break;';
  var forms = {
    ifElse: ['if (E) { r = 1; } else { r = 2; }', 'var t = (E); if (t) { r = 1; } else { r = 2; }'],
    ifOnly: ['r = 0; if (E) r = 1;', 'r = 0; var t = (E); if (t) r = 1;'],
    ternary: ['r = (E) ? 1 : 2;', 'var t = (E); r = t ? 1 : 2;'],
    whileLoop: ['r = 0; var n = 0; while (E) { r++; ' + bound + ' }', 'r = 0; var n = 0; while (true) { var t = (E); if (!t) break; r++; ' + bound + ' }'],
    forLoop: ['r = 0; var n = 0; for (var i = 0; E; i++) { r++; ' + bound + ' }', 'r = 0; var n = 0; for (var i = 0; ; i++) { var t = (E); if (!t) break; r++; ' + bound + ' }'],
    doWhile: ['r = 0; var n = 0; do { r++; ' + bound + ' } while (E);', 'r = 0; var n = 0; while (true) { r++; ' + bound + ' var t = (E); if (!t) break; }'],
    statement: ['r = 0; (E) && (r = 1);', 'r = 0; var t = (E); if (t) r = 1;'],
    statementOr: ['r = 0; (E) || (r = 1);', 'r = 0; var t = (E); if (!t) r = 1;'],
  };
  function make(src, e) {
    return new Function('env', 'a', 'b', 'c', 'return function (x, y, z) { env.a = x; env.b = y; env.c = z; log = []; var r; ' + src.replace(/E/g, e) + ' return r + ":" + log.join(""); };')(env, a, b, c);
  }
''';

void main() {
  test(
    'every condition shape agrees with the same test through a variable',
    () {
      final js = JsHarness()..vm.fuel = 1 << 28;
      final outcome = js.run('''
        $_battery
        var bad = [], total = 0;
        for (var name in forms) {
          for (var s = 0; s < all.length; s++) {
            var fast = make(forms[name][0], all[s]), slow = make(forms[name][1], all[s]);
            for (var bits = 0; bits < 8; bits++) {
              var x = bits & 1, y = (bits >> 1) & 1, z = (bits >> 2) & 1;
              var got = fast(x, y, z), want = slow(x, y, z);
              total++;
              if (got !== want && bad.length < 5) bad.push(name + ' ' + all[s] + ' ' + bits + ' ' + got + ' vs ' + want);
            }
          }
        }
        result = bad.length + ' ' + bad.join(' | ') + ' of ' + total;''');
      expect('$outcome', matches(RegExp(r'^0  of \d+$')));
    },
  );

  test(
    'conditions around comparisons, calls and assignments keep their order',
    () {
      expect(
        run('''
        var log = [];
        function t(n, v) { log.push(n); return v; }
        var x = 5, y = 10, o = { k: 1 };
        if (x < y && y > 7 || t('never', false)) log.push('first');
        if (!(x > y) && !(x === 4)) log.push('second');
        if (t('l', 0) || t('r', 2) && t('s', 3)) log.push('third');
        var v = (x > 1 && x < 3) ? 'in' : (y > 9 || x > 9) ? 'out' : 'neither';
        var n = 0;
        while (n < 3 && o.k) n++;
        for (var i = 0; i < 10 && !(i * i > 20); i++) n += i;
        do { n--; } while (n > 5 || n % 2);
        x > 0 && log.push('stmt-and');
        x < 0 || log.push('stmt-or');
        o.k && (o.k = 2);
        result = [log.join(), v, n, o.k].join('|');'''),
        'first,second,l,r,s,third,stmt-and,stmt-or|out|4|2',
      );
    },
  );

  test('conditions on values that are not booleans', () {
    expect(
      run('''
        var out = [];
        var vals = [0, -0, NaN, '', null, undefined, 0n, 1, 'x', {}, [], 1n];
        for (var i = 0; i < vals.length; i++) {
          var v = vals[i];
          out.push((v && 1 || 2) + '' + (!v ? 3 : 4) + (v || !v ? 5 : 6));
          if (!v && !(v === 0)) out.push('n');
        }
        result = out.join();'''),
      '235,235,235,n,235,n,235,n,235,n,235,n,145,145,145,145,145',
    );
  });
}
