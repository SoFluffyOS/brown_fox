import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('generators', () {
    test('return runs finally blocks and skips catch', () {
      expect(
        eval('''
          const log = [];
          function* g() { try { try { yield 1 } catch (e) { log.push('inner-catch') } finally { log.push('inner-finally') } } finally { log.push('outer-finally') } }
          const it = g(); it.next();
          const r = it.return('done');
          result = [JSON.stringify(r), log.join(), JSON.stringify(it.next())].join('|');
        '''),
        "'{\"value\":\"done\",\"done\":true}|inner-finally,outer-finally|{\"done\":true}'",
      );
    });

    test('a finally block can yield during return', () {
      expect(
        eval('''
          function* g() { try { yield 1 } finally { yield 'cleanup' } }
          const it = g(); it.next();
          const a = it.return('x'); const b = it.next();
          result = [a.value, a.done, b.value, b.done].join();
        '''),
        "'cleanup,false,x,true'",
      );
    });

    test('for-of break closes generators', () {
      expect(
        eval('''
          const log = [];
          function* g() { try { yield 1; yield 2 } finally { log.push('closed') } }
          for (const x of g()) { break }
          result = log.join();
        '''),
        "'closed'",
      );
    });
  });

  group('classes', () {
    test('static blocks run in order with this as the class', () {
      expect(
        eval('''
          const log = [];
          class A { static x = (log.push('field'), 1); static { log.push('block ' + this.name + ' ' + this.x); A.y = 2 } static z = (log.push('after'), 3) }
          result = [log.join('|'), A.y, A.z].join();
        '''),
        "'field|block A 1|after,2,3'",
      );
    });

    test('private names can be tested with in', () {
      expect(
        eval('''
          class A { #p = 1; static has(o) { return #p in o } }
          result = [A.has(new A()), A.has({})].join();
        '''),
        "'true,false'",
      );
    });
  });

  group('eval', () {
    test('returns the last expression value', () {
      expect(
        eval(
          'result = [eval("1+2"), eval("var q = 5; q * 2"), eval("({a:1}).a"), eval("if (true) { 7 } else { 8 }")].join()',
        ),
        "'3,10,1,7'",
      );
    });

    test('runs in the global scope and non-strings pass through', () {
      expect(
        eval(
          'eval("var viaEval = 4"); result = [viaEval, window.viaEval, eval(5), (0, eval)("typeof document")].join()',
        ),
        "'4,4,5,object'",
      );
    });

    test('syntax errors become SyntaxError exceptions', () {
      expect(
        eval('try { eval("1 +") } catch (e) { result = e.name }'),
        "'SyntaxError'",
      );
    });
  });

  group('built-ins', () {
    test('AggregateError and Promise.any', () {
      final dom = DomHarness('<html></html>');
      dom.run('''
        const e = new AggregateError([new Error('a'), 2], 'many', { cause: 'c' });
        globalThis.log = [e.name, e.message, e.errors.length, e.cause, e instanceof Error, Object.keys(e).length].join();
        Promise.any([Promise.reject(1), Promise.reject(2)]).catch(err => { globalThis.any = [err.name, err.errors.join(), err instanceof AggregateError].join() });
      ''');
      dom.advance(5);
      expect(dom.show('result = log'), "'AggregateError,many,2,c,true,0'");
      expect(dom.show('result = any'), "'AggregateError,1,2,true'");
    });

    test('WeakRef and FinalizationRegistry', () {
      expect(
        eval('''
          const o = { a: 1 }; const r = new WeakRef(o);
          const f = new FinalizationRegistry(() => {}); f.register(o, 'held');
          result = [r.deref() === o, f.unregister(o), Object.prototype.toString.call(r)].join();
        '''),
        "'true,false,[object WeakRef]'",
      );
    });

    test('Set methods', () {
      expect(
        eval('''
          const a = new Set([1, 2, 3]), b = new Set([3, 4]);
          const j = s => [...s].join('');
          result = [j(a.union(b)), j(a.intersection(b)), j(a.difference(b)), j(a.symmetricDifference(b)),
            new Set([1]).isSubsetOf(a), a.isSupersetOf(new Set([1, 2])), a.isDisjointFrom(new Set([9]))].join('|');
        '''),
        "'1234|3|12|124|true|true|true'",
      );
    });

    test('iterator helpers are lazy and chain', () {
      expect(
        eval('''
          function* nat() { let i = 0; while (true) yield i++; }
          const seen = [];
          const out = nat().filter(x => { seen.push(x); return x % 2 }).map(x => x * 10).drop(1).take(3).toArray();
          result = [out.join(), seen.length, [1, 2, 3].values().reduce((a, b) => a + b),
            [1, 2, 3].values().some(x => x > 2), Iterator.from([5, 6]).toArray().join(),
            [[1], [2, 3]].values().flatMap(x => x).toArray().join(), new Set([1, 2]).values().map(x => x + 1).toArray().join(),
            typeof Iterator, [1].values() instanceof Iterator].join('|');
        '''),
        "'30,50,70|8|6|true|5,6|1,2,3|2,3|function|true'",
      );
    });

    test('Array.fromAsync and Promise.try', () {
      final dom = DomHarness('<html></html>');
      dom.run('''
        globalThis.log = [];
        Array.fromAsync([Promise.resolve(1), 2]).then(a => log.push('fa:' + a.join()));
        Array.fromAsync((async function*() { yield 'x'; yield 'y' })(), s => s + s).then(a => log.push('ag:' + a.join()));
        Promise.try(() => 5).then(v => log.push('try:' + v));
        Promise.try(() => { throw new Error('boom') }).catch(e => log.push('caught ' + e.message));
      ''');
      dom.advance(10);
      expect(
        dom.show("result = log.slice().sort().join('|')"),
        "'ag:xx,yy|caught boom|fa:1,2|try:5'",
      );
    });

    test('Error.captureStackTrace sets a stack', () {
      expect(
        eval(
          'const e = { name: "Custom", message: "m" }; Error.captureStackTrace(e); result = [typeof e.stack, e.stack.startsWith("Custom: m")].join();',
        ),
        "'string,true'",
      );
    });

    test('SharedArrayBuffer and Atomics', () {
      expect(
        eval('''
          const sab = new SharedArrayBuffer(16);
          const a = new Int32Array(sab);
          const r = [Atomics.add(a, 0, 5), Atomics.add(a, 0, 2), Atomics.load(a, 0), Atomics.sub(a, 0, 1), Atomics.store(a, 1, 9),
            Atomics.exchange(a, 1, 3), Atomics.compareExchange(a, 1, 3, 8), Atomics.load(a, 1), Atomics.or(a, 2, 6), Atomics.and(a, 2, 3), Atomics.xor(a, 2, 1),
            Atomics.load(a, 2), Atomics.isLockFree(4), Atomics.notify(a, 0, 1), Atomics.wait(a, 0, 99)];
          result = [r.join(), sab.byteLength, sab instanceof SharedArrayBuffer, Object.prototype.toString.call(sab)].join('|');
        '''),
        "'0,5,7,7,9,9,3,8,0,6,2,3,true,0,not-equal|16|true|[object SharedArrayBuffer]'",
      );
    });

    test('regular expression match indices', () {
      expect(
        eval('''
          const m = /(?<word>b+)(c)?/d.exec('aabbbx');
          result = [m.indices[0].join(), m.indices[1].join(), m.indices[2], m.indices.groups.word.join()].join('|');
        '''),
        "'2,5|2,5||2,5'",
      );
    });
  });
}
