import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness run(String source) {
  final dom = DomHarness('<html><body></body></html>');
  dom.run(source);
  for (var index = 0; index < 5; index++) {
    dom.advance(5);
  }
  return dom;
}

String log(DomHarness dom) => dom.show("result = log.join('|')");

void main() {
  group('async generators', () {
    test('yield values and finish', () {
      final dom = run('''
        globalThis.log = [];
        async function* gen() { log.push('start'); yield 1; log.push('mid'); yield await Promise.resolve(2); return 3; }
        const g = gen();
        log.push(typeof g.next + ':' + (g[Symbol.asyncIterator]() === g));
        (async () => {
          log.push(JSON.stringify(await g.next()));
          log.push(JSON.stringify(await g.next()));
          log.push(JSON.stringify(await g.next()));
          log.push(JSON.stringify(await g.next()));
        })();
      ''');
      expect(
        log(dom),
        "'function:true|start|{\"value\":1,\"done\":false}|mid|{\"value\":2,\"done\":false}|{\"value\":3,\"done\":true}|{\"done\":true}'",
      );
    });

    test('requests queue up when made without waiting', () {
      final dom = run('''
        globalThis.log = [];
        async function* gen() { yield 'a'; yield 'b'; }
        const g = gen();
        Promise.all([g.next(), g.next(), g.next()]).then(rs => log.push(rs.map(r => r.value + ':' + r.done).join()));
      ''');
      expect(log(dom), "'a:false,b:false,undefined:true'");
    });

    test('throw and return interact with the body', () {
      final dom = run('''
        globalThis.log = [];
        async function* gen() { try { yield 1; yield 2 } catch (e) { log.push('caught ' + e); yield 'recovered' } }
        const g = gen();
        (async () => {
          await g.next();
          log.push((await g.throw('boom')).value);
          log.push(JSON.stringify(await g.return('bye')));
          log.push(JSON.stringify(await g.next()));
        })();
      ''');
      expect(
        log(dom),
        "'caught boom|recovered|{\"value\":\"bye\",\"done\":true}|{\"done\":true}'",
      );
    });

    test('errors inside the body reject the request', () {
      final dom = run('''
        globalThis.log = [];
        async function* gen() { yield 1; throw new Error('bad') }
        const g = gen();
        g.next().then(r => log.push(r.value));
        g.next().catch(e => log.push('rejected ' + e.message));
        g.next().then(r => log.push('done ' + r.done));
      ''');
      expect(log(dom), "'1|rejected bad|done true'");
    });

    test('object and class async generator methods', () {
      final dom = run('''
        globalThis.log = [];
        const o = { async *items() { yield 'x' } };
        class C { async *gen() { yield 'y' } static async *s() { yield 'z' } }
        (async () => {
          for await (const v of o.items()) log.push(v);
          for await (const v of new C().gen()) log.push(v);
          for await (const v of C.s()) log.push(v);
        })();
      ''');
      expect(log(dom), "'x|y|z'");
    });
  });

  group('for await', () {
    test('over async generators with break and cleanup', () {
      final dom = run('''
        globalThis.log = [];
        async function* gen() { try { yield 1; yield 2; yield 3 } finally { log.push('cleanup') } }
        (async () => {
          for await (const x of gen()) { log.push('got ' + x); if (x === 2) break; }
          log.push('after');
        })();
      ''');
      expect(log(dom), "'got 1|got 2|cleanup|after'");
    });

    test('over sync iterables of promises', () {
      final dom = run('''
        globalThis.log = [];
        (async () => {
          let sum = 0;
          for await (const x of [Promise.resolve(1), 2, new Promise(r => setTimeout(() => r(3), 10))]) sum += x;
          log.push(sum);
        })();
      ''');
      expect(log(dom), "'6'");
    });

    test('destructuring, continue and existing variables', () {
      final dom = run('''
        globalThis.log = [];
        async function* pairs() { yield [1, 'a']; yield [2, 'b']; yield [3, 'c'] }
        (async () => {
          for await (const [n, s] of pairs()) { if (n === 2) continue; log.push(n + s); }
          let last;
          for await (last of pairs());
          log.push('last ' + last[1]);
        })();
      ''');
      expect(log(dom), "'1a|3c|last c'");
    });

    test('custom async iterables and return on early exit', () {
      final dom = run('''
        globalThis.log = [];
        const iterable = {
          [Symbol.asyncIterator]() {
            let i = 0;
            return {
              next: async () => ({ value: i++, done: i > 3 }),
              return: async () => { log.push('closed'); return { done: true } },
            };
          },
        };
        (async () => {
          for await (const v of iterable) { log.push(v); if (v === 1) return; }
        })();
      ''');
      expect(log(dom), "'0|1|closed'");
    });

    test('errors thrown by the iterator propagate without closing it', () {
      final dom = run('''
        globalThis.log = [];
        async function* bad() { yield 1; throw new Error('oops') }
        (async () => {
          try { for await (const v of bad()) log.push(v) } catch (e) { log.push('caught ' + e.message) }
        })();
      ''');
      expect(log(dom), "'1|caught oops'");
    });

    test('for await outside async functions is a syntax error', () {
      final dom = DomHarness('<html></html>');
      dom.run('function f() { for await (const x of []) {} }');
      expect(
        dom.reports.single,
        contains('for await is only valid in async functions'),
      );
    });

    test('top-level for await in modules', () {
      final dom = DomHarness(
        '<html><head><script type="module" src="m.js"></script></head></html>',
        scripts: {
          'm.js':
              'globalThis.out = []; for await (const x of [1, 2]) out.push(x); out.push("done");',
        },
      )..load();
      dom.advance(10);
      expect(dom.show('result = out.join()'), "'1,2,done'");
    });

    test('ReadableStream is async iterable', () {
      final dom = run('''
        globalThis.log = [];
        const stream = new ReadableStream({ start(c) { c.enqueue('a'); c.enqueue('b'); c.close(); } });
        (async () => { for await (const chunk of stream) log.push(chunk); log.push('end'); })();
      ''');
      expect(log(dom), "'a|b|end'");
    });
  });

  group('yield* in async generators', () {
    test('delegates to an async generator and takes its return value', () {
      final dom = run('''
        globalThis.log = [];
        async function* inner() { yield 'a'; await null; yield 'b'; return 'R'; }
        async function* outer() { yield 0; const r = yield* inner(); log.push('ret ' + r); yield 9; }
        (async () => { for await (const v of outer()) log.push(v); log.push('end'); })();
      ''');
      expect(log(dom), "'0|a|b|ret R|9|end'");
    });

    test('delegates to sync iterables and awaits promised items', () {
      final dom = run('''
        globalThis.log = [];
        async function* outer() {
          yield* [1, Promise.resolve(2)];
          yield* 'xy';
          yield* new Set([7]);
        }
        (async () => { for await (const v of outer()) log.push(v); })();
      ''');
      expect(log(dom), "'1|2|x|y|7'");
    });

    test('delegates to a custom async iterable', () {
      final dom = run('''
        globalThis.log = [];
        const source = {
          [Symbol.asyncIterator]() {
            let i = 0;
            return { next: async () => ({ value: i, done: i++ >= 3 }) };
          },
        };
        async function* outer() { yield* source; yield 'tail'; }
        (async () => { for await (const v of outer()) log.push(v); })();
      ''');
      expect(log(dom), "'0|1|2|tail'");
    });

    test('recursive delegation walks a tree in order', () {
      final dom = run('''
        globalThis.log = [];
        async function* walk(node) {
          yield node.name;
          for (const child of node.children ?? []) yield* walk(child);
        }
        const tree = { name: 'a', children: [
          { name: 'b', children: [{ name: 'c' }] }, { name: 'd' }] };
        (async () => { for await (const n of walk(tree)) log.push(n); })();
      ''');
      expect(log(dom), "'a|b|c|d'");
    });

    test('errors from the inner generator reach the outer consumer', () {
      final dom = run('''
        globalThis.log = [];
        async function* inner() { yield 1; throw new Error('inner bad'); }
        async function* outer() {
          try { yield* inner(); } catch (e) { log.push('caught ' + e.message); }
          yield 'after';
        }
        (async () => { for await (const v of outer()) log.push(v); })();
      ''');
      expect(log(dom), "'1|caught inner bad|after'");
    });

    test('a manual consumer drives the delegation with next', () {
      final dom = run('''
        globalThis.log = [];
        async function* inner() { yield 'i1'; yield 'i2'; }
        async function* outer() { yield* inner(); }
        const g = outer();
        (async () => {
          log.push(JSON.stringify(await g.next()));
          log.push(JSON.stringify(await g.next()));
          log.push(JSON.stringify(await g.next()));
        })();
      ''');
      expect(
        log(dom),
        "'{\"value\":\"i1\",\"done\":false}|{\"value\":\"i2\",\"done\":false}|{\"done\":true}'",
      );
    });
  });
}
