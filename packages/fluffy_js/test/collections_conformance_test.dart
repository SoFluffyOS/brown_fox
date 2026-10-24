import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('live iteration', () {
    test('a Set skips deleted values and visits ones added meanwhile', () {
      expect(
        eval('''
          const s = new Set([1, 2, 3]); const seen = [];
          for (const x of s) { seen.push(x); if (x === 1) { s.delete(2); s.add(9) } }
          result = seen.join();
        '''),
        "'1,3,9'",
      );
    });

    test('a Map does the same', () {
      expect(
        eval('''
          const m = new Map([[1, 'a'], [2, 'b']]); const seen = [];
          for (const [k] of m) { seen.push(k); if (k === 1) { m.delete(2); m.set(5, 'z') } }
          result = seen.join();
        '''),
        "'1,5'",
      );
    });

    test('an iterator object stays live as the collection grows', () {
      expect(
        eval('''
          const s = new Set([1, 2]); const seen = [];
          for (const x of s.values()) { seen.push(x); if (seen.length < 4) s.add(x + 10) }
          result = seen.join();
        '''),
        "'1,2,11,12,21'",
      );
    });

    test('an array iterator sees elements pushed after it was made', () {
      expect(
        eval(
          'const a = [1, 2, 3]; const it = a[Symbol.iterator](); it.next(); a.push(4); result = [...it].join()',
        ),
        "'2,3,4'",
      );
    });

    test('NaN keys come back as NaN', () {
      expect(
        eval(
          'result = [[...new Map([[NaN, 1]]).keys()].map(String), [...new Set([NaN])].map(String)].join()',
        ),
        "'NaN,NaN'",
      );
    });

    test('iterators report their kind', () {
      expect(
        eval('''
          const t = x => Object.prototype.toString.call(x);
          result = [t([].values()), t(new Map().keys()), t(new Set().entries()), t(''[Symbol.iterator]())].join();
        '''),
        "'[object Array Iterator],[object Map Iterator],[object Set Iterator],[object String Iterator]'",
      );
    });
  });

  group('Array subclasses', () {
    test('map, filter, slice and concat return the subclass', () {
      expect(
        eval('''
          class MyArr extends Array { sum() { return this.reduce((a, b) => a + b, 0) } }
          const m = MyArr.from([1, 2, 3]);
          result = [m instanceof MyArr, m.map(x => x * 2).sum(), m.filter(x => x > 1) instanceof MyArr, m.slice(1).length, m.concat([4]).sum(), MyArr.of(1, 2).sum()].join();
        '''),
        "'true,12,true,2,10,3'",
      );
    });

    test('Symbol.species can opt out', () {
      expect(
        eval('''
          class P extends Array { static get [Symbol.species]() { return Array } }
          result = [new P(1, 2).map(x => x) instanceof P, Array[Symbol.species] === Array].join();
        '''),
        "'false,true'",
      );
    });
  });

  group('collection statics and generics', () {
    test('Map.groupBy and Object.fromEntries of a Map', () {
      expect(
        eval(
          "result = [Map.groupBy([1, 2, 3], x => x % 2).get(1).join(), Object.fromEntries(new Map([['a', 1]])).a].join('|')",
        ),
        "'1,3|1'",
      );
    });

    test('Array methods accept a string receiver', () {
      expect(
        eval(
          "result = [Array.prototype.slice.call('abc').join(), Array.prototype.map.call('abc', x => x + x).join()].join('|')",
        ),
        "'a,b,c|aa,bb,cc'",
      );
    });

    test('weak collections reject primitive keys', () {
      expect(
        eval('''
          const names = [];
          try { new WeakMap().set(1, 1) } catch (e) { names.push(e.name) }
          try { new WeakSet().add('x') } catch (e) { names.push(e.name) }
          result = names.join();
        '''),
        "'TypeError,TypeError'",
      );
    });
  });
}
