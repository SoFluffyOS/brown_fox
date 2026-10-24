import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Script that builds `s` past the rope threshold, in the given [scope].
const _build = '''
  var big = '';
  for (var i = 0; i < 300; i++) { big += 'xy'; }
''';

void main() {
  group('globals', () {
    test('behave as ordinary strings', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big;
          s += '!';
          result = [
            typeof s, s.length, s.charAt(600), s[600], s.indexOf('!'),
            s.slice(-3), s === big + '!', s == big + '!', s > big,
            s.toUpperCase().length, s.split('x').length,
          ].join('|');
        '''),
        'string|601|!|!|600|xy!|true|true|true|601|301',
      );
    });

    test('work as Map and object keys and in JSON', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big; s += 'end';
          var m = new Map(); m.set(s, 1);
          var o = {}; o[s] = 2;
          var other = big + 'end';
          result = [m.get(other), o[other], JSON.stringify({k: s}).length,
            JSON.parse(JSON.stringify(s)) === other,
            Object.keys(o)[0] === other].join('|');
        '''),
        '1|2|611|true|true',
      );
    });

    test('are visible through globalThis and window reads', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big; s += 'tail';
          result = [globalThis.s.length, typeof globalThis.s,
            Object.getOwnPropertyDescriptor(globalThis, 's').value.length,
            Object.values({s}).length, ('s' in globalThis)].join('|');
        '''),
        '604|string|604|1|true',
      );
    });

    test('a copy taken mid-build keeps its value', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big; s += 'a';
          var copy = s;
          s += 'b';
          s += 'c';
          result = [copy.slice(-2), s.slice(-4), copy.length, s.length]
            .join('|');
        '''),
        'ya|yabc|601|603',
      );
    });

    test('reads between appends see every append', () {
      final js = JsHarness();
      expect(
        js.run('''
          var s = '', sizes = [];
          for (var i = 0; i < 400; i++) { s += 'ab'; sizes.push(s.length); }
          result = sizes[0] + '|' + sizes[299] + '|' + sizes[399] + '|' + s.length;
        '''),
        '2|600|800|800',
      );
    });

    test('numbers, undefined, null and booleans convert like +', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big; s += 1; s += null; s += undefined; s += true; s += 1.5;
          result = s.slice(600);
        '''),
        '1nullundefinedtrue1.5',
      );
    });

    test('objects use their primitive value', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big;
          s += { toString() { return 'T'; } };
          s += [1, 2];
          s += { valueOf() { return 7; } };
          result = s.slice(600);
        '''),
        'T1,27',
      );
    });

    test('a number stays a number', () {
      final js = JsHarness();
      expect(
        js.run(
          'var n = 1; n += 2; n += n; var t = n; t += "x"; result = n + typeof n + t;',
        ),
        '6number6x',
      );
    });

    test('an undefined global still throws', () {
      final js = JsHarness();
      expect(
        js.run('try { nope += "x"; } catch (e) { result = e.name; }'),
        'ReferenceError',
      );
    });

    test('the old value is used when the right side appends too', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big;
          function side() { s += 'IN'; return 'R'; }
          s += side();
          result = s.slice(600);
        '''),
        'R',
      );
    });

    test('a right side that reassigns the target is overwritten', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big;
          function reset() { s = 'new'; return 'R'; }
          s += reset();
          result = s.length + ':' + s.slice(-3);
        '''),
        '601:xyR',
      );
    });

    test('a frozen global object keeps its value', () {
      final js = JsHarness();
      js.run('''
        $_build
        var s = big;
        Object.freeze(globalThis);
        s += 'zzz';
        console.log(s.length);
      ''');
      expect(js.logs, ['600']);
    });

    test('a global setter-backed name still runs its setter', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var log = [];
          Object.defineProperty(globalThis, 'acc', {
            get() { return big; },
            set(v) { log.push(v.length); },
            configurable: true,
          });
          acc += 'zz';
          result = log.join();
        '''),
        '602',
      );
    });
  });

  group('locals', () {
    test('build and return', () {
      final js = JsHarness();
      expect(
        js.run('''
          function build(n) {
            let out = '';
            for (let i = 0; i < n; i++) { out += 'ab'; }
            return out;
          }
          var s = build(500);
          result = [s.length, typeof s, s.slice(0, 4), s === 'ab'.repeat(500)]
            .join('|');
        '''),
        '1000|string|abab|true',
      );
    });

    test('reads and method calls between appends', () {
      final js = JsHarness();
      expect(
        js.run('''
          function build() {
            let out = '';
            const seen = [];
            for (let i = 0; i < 300; i++) {
              out += 'ab';
              if (i % 100 === 99) seen.push(out.length);
            }
            return seen.join(',') + '|' + out.endsWith('ab');
          }
          result = build();
        '''),
        '200,400,600|true',
      );
    });

    test('a captured variable grows from closures', () {
      final js = JsHarness();
      expect(
        js.run('''
          function build() {
            let out = '';
            const add = (p) => { out += p; };
            for (let i = 0; i < 400; i++) add('ab');
            const grab = () => out;
            return grab().length + ':' + out.length;
          }
          result = build();
        '''),
        '800:800',
      );
    });

    test('closures capture a snapshot per loop iteration', () {
      final js = JsHarness();
      expect(
        js.run('''
          const fns = [];
          for (let s = 'q'.repeat(300); s.length < 303; s += 'z') {
            fns.push(() => s.length);
          }
          result = fns.map(f => f()).join();
        '''),
        '300,301,302',
      );
    });

    test('right side that appends to the same local', () {
      final js = JsHarness();
      expect(
        js.run('''
          function run() {
            let s = 'x'.repeat(300);
            const side = () => { s += 'IN'; return 'R'; };
            s += side();
            return s.length + ':' + s.slice(-3);
          }
          result = run();
        '''),
        '301:xxR',
      );
    });

    test('generators keep a rope across yields', () {
      final js = JsHarness();
      expect(
        js.run('''
          function* gen() {
            let s = 'a'.repeat(300);
            for (let i = 0; i < 3; i++) { s += yield s.length; }
            return s.slice(-3);
          }
          const g = gen();
          g.next(); g.next('1'); g.next('2');
          result = g.next('3').value;
        '''),
        '123',
      );
    });

    test('await inside the right side', () {
      final js = JsHarness();
      expect(
        js.run('''
          async function run() {
            let s = 'a'.repeat(300);
            s += await Promise.resolve('B');
            s += await Promise.resolve('C');
            result = s.slice(-2) + s.length;
          }
          run();
        '''),
        'BC302',
      );
    });

    test('parameters and numeric accumulators', () {
      final js = JsHarness();
      expect(
        js.run('''
          function f(s, n) { for (let i = 0; i < 300; i++) { s += 'ab'; n += i; } return s.length + ':' + n; }
          result = f('', 0);
        '''),
        '600:44850',
      );
    });

    test('an expression that uses the value works', () {
      final js = JsHarness();
      expect(
        js.run('''
          function f() {
            let s = 'a'.repeat(300);
            const t = (s += 'b');
            return t.length + ':' + s.length + ':' + (s += 'c').length;
          }
          result = f();
        '''),
        '301:301:302',
      );
    });
  });
}
