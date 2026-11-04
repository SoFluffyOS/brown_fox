import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_workers/fluffy_workers.dart';
import 'package:test/test.dart';

DomHarness page({Map<String, String> scripts = const {}}) => DomHarness(
  '<html><body></body></html>',
  scripts: scripts,
  extensions: const [WorkersExtension()],
);

String run(DomHarness dom, String source, {int steps = 40}) {
  dom.run('globalThis.log = [];\n$source');
  for (var step = 0; step < steps; step++) {
    dom.advance(1);
  }
  return dom.show("result = log.join('|')");
}

const _blobWorker = '''
  function spawn(code, options) {
    const url = URL.createObjectURL(new Blob([code], { type: 'text/javascript' }));
    return new Worker(url, options);
  }
''';

void main() {
  group('messages', () {
    test('a blob worker answers messages through onmessage', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("onmessage = (e) => postMessage({ doubled: e.data * 2, from: typeof self });");
          log.push(w instanceof Worker, w instanceof EventTarget);
          w.onmessage = (e) => log.push('got ' + e.data.doubled + ' ' + e.data.from + ' ' + (e instanceof MessageEvent));
          w.postMessage(21);
        '''),
        "'true|true|got 42 object true'",
      );
      expect(dom.reports, isEmpty);
    });

    test('a script file from the page loader works with addEventListener', () {
      final dom = page(
        scripts: {
          'echo.js': '''
            self.addEventListener('message', function (e) {
              self.postMessage('echo:' + e.data);
            });
            postMessage('ready');
          ''',
        },
      );
      expect(
        run(dom, '''
          const w = new Worker('echo.js');
          w.addEventListener('message', (e) => {
            log.push(e.data);
            if (e.data === 'ready') w.postMessage('hi');
          });
        '''),
        "'ready|echo:hi'",
      );
    });

    test('messages sent right after construction are queued', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("const seen = []; onmessage = (e) => { seen.push(e.data); postMessage(seen.join('+')); };");
          w.onmessage = (e) => log.push(e.data);
          w.postMessage('a'); w.postMessage('b'); w.postMessage('c');
        '''),
        "'a|a+b|a+b+c'",
      );
    });

    test('data is cloned across both ways and keeps its shape', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("onmessage = (e) => { e.data.list.push(4); e.data.when.setTime(7); postMessage(e.data); };");
          const sent = { list: [1, 2, 3], when: new Date(1), map: new Map([['k', { n: 1 }]]), bytes: new Uint8Array([1, 2, 3]), text: 'x' };
          w.onmessage = (e) => {
            const d = e.data;
            log.push(d.list.join(), d.when.getTime(), d.map.get('k').n, d.bytes.length, d.bytes[2], d.text,
              d.list instanceof Array, d.when instanceof Date, d.map instanceof Map, d !== sent);
            log.push('page copy ' + sent.list.length + ' ' + sent.when.getTime());
          };
          w.postMessage(sent);
        '''),
        "'1,2,3,4|7|1|3|3|x|true|true|true|true|page copy 3 1'",
      );
    });

    test('functions cannot be posted', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("");
          try { w.postMessage({ f() {} }); } catch (e) { log.push(e.name); }
        '''),
        "'DataCloneError'",
      );
    });
  });

  group('worker scope', () {
    test('timers, importScripts, name, location and no DOM', () {
      final dom = page(scripts: {'lib.js': 'self.libLoaded = 42;'});
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn(`
            importScripts('lib.js');
            let n = 0;
            const id = setInterval(() => { n++; if (n === 3) { clearInterval(id); postMessage('ticks ' + n); } }, 2);
            setTimeout(() => postMessage(['lib ' + libLoaded, typeof document, typeof window, self === globalThis, name, typeof location.href, typeof performance.now()].join()), 1);
          `, { name: 'job' });
          w.onmessage = (e) => log.push(e.data);
        ''', steps: 60),
        "'lib 42,undefined,undefined,true,job,string,number|ticks 3'",
      );
    });

    test('promises and async functions run inside a worker', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn(`
            onmessage = async (e) => {
              const v = await Promise.resolve(e.data + 1);
              await new Promise(r => setTimeout(r, 3));
              postMessage(v);
            };
          `);
          w.onmessage = (e) => log.push(e.data);
          w.postMessage(1);
        '''),
        "'2'",
      );
    });

    test('console output of a worker reaches the page console', () {
      final dom = page();
      run(dom, '''
        $_blobWorker
        spawn("console.log('from worker', 1);");
      ''');
      expect(dom.logs, contains('from worker 1'));
    });

    test('state stays inside the worker', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          globalThis.shared = 'page';
          const w = spawn("self.shared = 'worker'; postMessage(self.shared);");
          w.onmessage = (e) => log.push(e.data + ' ' + globalThis.shared);
        '''),
        "'worker page'",
      );
    });
  });

  group('lifecycle and errors', () {
    test('terminate stops delivery both ways', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("onmessage = (e) => postMessage('late'); setInterval(() => postMessage('tick'), 1);");
          let ticks = 0;
          w.onmessage = (e) => { if (e.data === 'tick' && ++ticks === 2) { w.terminate(); log.push('terminated'); } else log.push(e.data); };
          setTimeout(() => w.postMessage('after'), 30);
        ''', steps: 80),
        "'tick|terminated'",
      );
    });

    test('close() inside the worker ends it', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("postMessage('one'); close(); postMessage('two'); setTimeout(() => postMessage('three'), 1);");
          w.onmessage = (e) => log.push(e.data);
        '''),
        "'one'",
      );
    });

    test('an uncaught error becomes an error event on the worker', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("throw new Error('boom');");
          w.onerror = (e) => { log.push(e.message, e instanceof ErrorEvent); e.preventDefault(); };
        '''),
        "'Uncaught Error: boom|true'",
      );
      expect(dom.logs, isEmpty);
    });

    test('an unhandled error is logged to the page console', () {
      final dom = page();
      run(dom, '''
        $_blobWorker
        spawn("null.x;");
      ''');
      expect(dom.logs.single, startsWith('Uncaught TypeError'));
    });

    test('a missing script fires an error event', () {
      final dom = page();
      expect(
        run(dom, '''
          const w = new Worker('missing.js');
          w.onerror = (e) => { log.push('error ' + e.message.startsWith('Failed to load')); e.preventDefault(); };
        '''),
        "'error true'",
      );
    });

    test('a runaway loop is stopped by the budget and the page goes on', () {
      final dom = page();
      expect(
        run(dom, '''
          $_blobWorker
          const w = spawn("onmessage = () => { while (true) {} };");
          w.onerror = (e) => { log.push('stopped'); e.preventDefault(); };
          w.postMessage(1);
          setTimeout(() => log.push('page alive'), 5);
        ''', steps: 80),
        "'stopped|page alive'",
      );
    });

    test('new Worker without the new operator or arguments throws', () {
      final dom = page();
      expect(
        run(dom, '''
          try { Worker('x'); } catch (e) { log.push(e.name); }
          try { new Worker(); } catch (e) { log.push(e.name); }
        '''),
        "'TypeError|TypeError'",
      );
    });
  });
}
