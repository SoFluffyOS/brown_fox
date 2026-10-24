import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

/// Array methods called on an array run their script callbacks inside the
/// interpreter loop; called through `Array.prototype.x.call` they run in Dart.
/// Both must agree.
const _helpers = '''
  function show(v) {
    if (v === undefined) return 'undefined';
    if (typeof v === 'number' && v !== v) return 'NaN';
    if (Array.isArray(v)) return '[' + Array.from(v, show).join(',') + ']';
    if (v && typeof v === 'object') return JSON.stringify(v);
    return String(v);
  }
  function both(name, make, ...args) {
    var a = make(), b = make();
    var log1 = [], log2 = [];
    var r1, r2;
    try { r1 = show(a[name](...args.map(f => typeof f === 'function' ? wrap(f, log1) : f))); } catch (e) { r1 = 'threw ' + e.name; }
    try { r2 = show(Array.prototype[name].call(b, ...args.map(f => typeof f === 'function' ? wrap(f, log2) : f))); } catch (e) { r2 = 'threw ' + e.name; }
    return [r1 === r2 && log1.join() === log2.join() && show(a) === show(b) ? 'same' : 'DIFF ' + r1 + ' / ' + r2 + ' | ' + log1.join() + ' / ' + log2.join() + ' | ' + show(a) + ' / ' + show(b)];
  }
  function wrap(f, log) { return function () { log.push(Array.prototype.slice.call(arguments, 0, 2).join(':')); return f.apply(this, arguments); }; }
''';

void main() {
  group('callbacks of array methods agree with the built-ins', () {
    test('every method on dense arrays', () {
      expect(
        run('''
          $_helpers
          var out = [];
          var make = () => [3, 1, 4, 1, 5, 9, 2, 6];
          out.push(both('forEach', make, x => x * 2));
          out.push(both('map', make, (x, i) => x + i));
          out.push(both('filter', make, x => x % 2));
          out.push(both('find', make, x => x > 4));
          out.push(both('find', make, x => x > 40));
          out.push(both('findIndex', make, x => x == 1));
          out.push(both('findIndex', make, x => x == 100));
          out.push(both('some', make, x => x > 8));
          out.push(both('some', make, x => x > 80));
          out.push(both('every', make, x => x > 0));
          out.push(both('every', make, x => x < 6));
          out.push(both('reduce', make, (a, x) => a + x));
          out.push(both('reduce', make, (a, x, i) => a + x * i, 100));
          out.push(both('sort', make, (a, b) => a - b));
          out.push(both('sort', make, (a, b) => b - a));
          result = out.join(' ');'''),
        List.filled(15, 'same').join(' '),
      );
    });

    test('empty, one-element, holey and sparse arrays', () {
      expect(
        run('''
          $_helpers
          var out = [];
          for (var make of [() => [], () => [7], () => [1, , 3], () => [, ,], () => [undefined, 2, undefined]]) {
            out.push(both('forEach', make, x => x));
            out.push(both('map', make, x => x));
            out.push(both('filter', make, x => true));
            out.push(both('find', make, x => x === undefined));
            out.push(both('findIndex', make, x => x === undefined));
            out.push(both('some', make, x => x === undefined));
            out.push(both('every', make, x => x !== undefined));
            out.push(both('reduce', make, (a, x) => a + x, 0));
            out.push(both('reduce', make, (a, x) => a + x));
            out.push(both('sort', make, (a, b) => a - b));
          }
          result = out.join(' ');'''),
        List.filled(50, 'same').join(' '),
      );
    });

    test(
      'this, arguments, defaults, rest and callbacks that return odd values',
      () {
        expect(
          run('''
          $_helpers
          var out = [];
          var make = () => [1, 2, 3];
          var ctx = { k: 10 };
          out.push(both('map', make, function (x) { return this && this.k; }, ctx));
          out.push(both('map', make, function () { return arguments.length; }));
          out.push(both('map', make, function (a, b, c, d = 5) { return d; }));
          out.push(both('map', make, (...r) => r.length));
          out.push(both('map', make, function () { 'use strict'; return typeof this; }));
          out.push(both('map', make, x => undefined));
          out.push(both('filter', make, x => NaN));
          out.push(both('filter', make, x => 'yes'));
          out.push(both('find', make, x => 0));
          out.push(both('sort', make, () => undefined));
          out.push(both('sort', make, () => NaN));
          out.push(both('sort', make, () => '1'));
          out.push(both('sort', () => [3, 1, 2], (a, b) => a > b));
          out.push(both('sort', () => [3, 1, 2], (a, b) => b - a));
          out.push(both('reduce', make, (a, x) => undefined, 0));
          result = out.join(' ');'''),
          List.filled(15, 'same').join(' '),
        );
      },
    );

    test('sort is stable and puts undefined and holes last', () {
      expect(
        run(
          '''
          var people = [];
          for (var i = 0; i < 40; i++) people.push({ n: i, g: i % 3 });
          people.sort((a, b) => a.g - b.g);
          var stable = true;
          for (var i = 1; i < people.length; i++) {
            if (people[i - 1].g === people[i].g && people[i - 1].n > people[i].n) stable = false;
          }
          var mixed = [3, undefined, 1, , 2, undefined];
          mixed.sort((a, b) => b - a);
          result = [stable, people[0].n, people[39].n, mixed.length, String(mixed[0]), 2 in mixed, 4 in mixed, 5 in mixed].join();''',
        ),
        'true,0,38,6,3,true,true,false',
      );
    });

    test(
      'sort handles many elements and a comparator that is not consistent',
      () {
        expect(
          run('''
          var a = [];
          for (var i = 0; i < 3000; i++) a.push((i * 7919) % 1009);
          var b = a.slice().sort((x, y) => x - y);
          var ok = true;
          for (var i = 1; i < b.length; i++) if (b[i - 1] > b[i]) ok = false;
          var c = a.slice().sort(() => Math.random() - 0.5);
          var sameSet = c.slice().sort((x, y) => x - y).join() === b.join();
          result = [ok, sameSet, b.length, c.length].join();'''),
          'true,true,3000,3000',
        );
      },
    );
  });

  group('callbacks that throw, nest or change the array', () {
    test('an exception in a callback leaves the interpreter usable', () {
      expect(
        run('''
          var log = [];
          try { [1, 2, 3].forEach(x => { if (x == 2) throw new Error('stop'); log.push(x); }); } catch (e) { log.push(e.message); }
          try { [3, 1, 2].sort((a, b) => { throw new RangeError('cmp'); }); } catch (e) { log.push(e.name); }
          var kept = [3, 1, 2];
          try { kept.sort((a, b) => { throw 1; }); } catch (e) {}
          log.push(kept.join());
          log.push([1, 2, 3].map(x => x * 2).join('+'));
          try { [1].reduce((a, x) => { null.x; }, 0); } catch (e) { log.push(e.constructor.name); }
          function f() { return [1, 2].map(x => { try { if (x == 1) throw 'a'; return x; } catch (e) { return e; } finally { log.push('f' + x); } }); }
          log.push(f().join());
          result = log.join('|');'''),
        '1|stop|RangeError|3,1,2|2+4+6|TypeError|f1|f2|a,2',
      );
    });

    test('callbacks nest, recurse and call natives that call script', () {
      expect(
        run('''
          var out = [];
          [1, 2].forEach(a => [10, 20].forEach(b => out.push(a * b)));
          out.push([[1, 2], [3]].map(row => row.map(x => x + 1).reduce((s, x) => s + x, 0)).join());
          function depth(n) { return n == 0 ? 0 : [n].map(x => depth(x - 1) + 1)[0]; }
          out.push(depth(50));
          out.push([3, 1, 2].map(x => [x, x + 1].sort((a, b) => b - a)[0]).join());
          out.push(JSON.stringify([1, 2].map(x => ({ toJSON() { return [x].map(y => y * 3); } }))));
          out.push([1, 2, 3].filter(x => [1, 3].some(y => y == x)).join());
          result = out.join('|');'''),
        '10|20|20|40|5,4|50|4,2,3|[[3],[6]]|1,3',
      );
    });

    test(
      'a callback that changes the array sees and affects what the built-in does',
      () {
        expect(
          run(
            '''
          var a = [1, 2, 3, 4];
          var seen = [];
          a.forEach((x, i) => { seen.push(x); if (i == 0) a[2] = 30; if (i == 1) a.length = 3; });
          var b = [1, 2, 3];
          var mapped = b.map((x, i) => { if (i == 0) delete b[1]; return x; });
          var c = [5, 6, 7];
          var removed = c.filter((x, i) => { if (i == 0) c.pop(); return true; });
          result = [seen.join(), String(mapped.length), 1 in mapped, removed.join()].join('|');''',
          ),
          '1,2,30|3|false|5,6',
        );
      },
    );

    test('locals start clean and closures capture one value per call', () {
      expect(
        run(
          '''
          var fresh = true, fns = [], boxes = [];
          [1, 2, 3].forEach(function (v) {
            var seen;
            if (seen !== undefined) fresh = false;
            seen = v;
            fns.push(() => v + seen);
          });
          [1, 2, 3].map((v, i) => { let box = { v }; boxes.push(box); return box; });
          result = [fresh, fns.map(f => f()).join(), boxes.map(b => b.v).join()].join('|');''',
        ),
        'true|2,4,6|1,2,3',
      );
    });
  });

  group('callbacks the interpreter does not run in its loop', () {
    test('natives, bound, async, generator and class callbacks still work', () {
      expect(
        run('''
          var out = [];
          out.push(['1', '2'].map(Number).join());
          out.push([0, 1, 2].filter(Boolean).join());
          out.push([1, 2].map(function (x) { return x + this.d; }.bind({ d: 5 })).join());
          out.push([1, 2].map(function* (x) { yield x; }).length);
          out.push([1, 2].map(async x => x).every(p => p instanceof Promise));
          try { [1].forEach(class A {}); } catch (e) { out.push(e.name); }
          try { [1].forEach(5); } catch (e) { out.push(e.name); }
          try { [].reduce((a, b) => a); } catch (e) { out.push(e.name); }
          out.push([2, 1].sort(undefined).join());
          out.push(String(['b', 'a'].sort()));
          result = out.join('|');'''),
        '1,2|1,2|6,7|2|true|TypeError|TypeError|TypeError|1,2|a,b',
      );
    });

    test('other receivers use the built-in', () {
      expect(
        run('''
          var out = [];
          out.push(Array.prototype.map.call('abc', c => c + c).join());
          out.push(Array.prototype.filter.call({ length: 3, 0: 'x', 1: 'y', 2: 'z' }, (c, i) => i != 1).join());
          out.push(Array.prototype.forEach.call(new Set([1]), x => x));
          result = out.join('|');'''),
        'aa,bb,cc|x,z|',
      );
    });
  });

  group('limits', () {
    test('an endless callback stops at the fuel budget', () {
      for (final source in const [
        '[1].forEach(() => { while (true) {} });',
        '[1, 2].map(() => { for (;;) {} });',
        '[2, 1].sort(() => { while (1) {} });',
        'var a = []; for (var i = 0; i < 100000; i++) a.push(i); a.forEach(x => x);',
        'var a = []; for (var i = 0; i < 100000; i++) a.push(i); a.sort((x, y) => y - x);',
      ]) {
        final js = JsHarness()..vm.fuel = 20000;
        expect(
          () => js.run(source),
          throwsA(isA<FuelExhausted>()),
          reason: source,
        );
      }
    });

    test('runaway recursion through callbacks is a RangeError', () {
      expect(
        run('''
          function loop(n) { return [n].map(x => loop(x + 1)); }
          try { loop(0); result = 'no'; } catch (e) { result = e.name; }'''),
        'RangeError',
      );
    });

    test('a long loop keeps the stack where it was', () {
      expect(
        run(
          '''
          var a = [];
          for (var i = 0; i < 20000; i++) a.push(i);
          var s = 0;
          a.forEach(x => { s += x; });
          var mapped = a.map(x => x * 2);
          var filtered = a.filter(x => x % 2);
          result = [s, mapped[19999], filtered.length, a.reduce((p, x) => p + x, 0), a.find(x => x == 19999)].join();''',
        ),
        '199990000,39998,10000,199990000,19999',
      );
    });
  });

  group('generators and async functions', () {
    test('a loop inside a generator and an async function', () {
      expect(
        run('''
          function* g() { var t = 0; [1, 2, 3].forEach(x => { t += x; }); yield t; yield [4, 5].map(x => x * 2).join(); }
          var items = [...g()];
          var late = [];
          (async function () { await null; late.push([1, 2].map(x => x + 1).join()); await null; late.push([3, 1, 2].sort((a, b) => a - b).join()); })();
          result = items.join('|');
          globalThis.late = late;'''),
        '6|8,10',
      );
    });
  });
}
