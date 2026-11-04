import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:test/test.dart';

/// Runs [source] with a fetch handler that answers `/ok/*` and fails the rest.
Future<String> run(String source, {List<String>? requested}) async {
  final dom = DomHarness(
    '<html><body></body></html>',
    baseUrl: 'https://site.test/app/index.html',
    extensions: const [StorageExtension()],
  );
  dom.runtime.window.fetchHandler = (url, method, body, headers) async {
    requested?.add(url);
    if (url.contains('/ok/')) {
      return FetchResponse(
        status: 200,
        statusText: 'OK',
        body: 'body of $url',
      );
    }
    return const FetchResponse(status: 404, statusText: 'Not Found', body: '');
  };
  dom.run('globalThis.log = [];\n$source');
  for (var round = 0; round < 10; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
  expect(dom.reports, isEmpty);
  return dom.show("result = log.join('|')");
}

void main() {
  group('caches', () {
    test('open, has, keys and delete manage named caches', () async {
      expect(
        await run('''
          (async () => {
            log.push(await caches.has('v1'));
            const a = await caches.open('v1');
            const again = await caches.open('v1');
            await caches.open('v2');
            log.push(a === again, a instanceof Cache, caches instanceof CacheStorage);
            log.push(await caches.has('v1'));
            log.push((await caches.keys()).join());
            log.push(await caches.delete('v1'), await caches.delete('v1'));
            log.push((await caches.keys()).join());
          })();
        '''),
        "'false|true|true|true|true|v1,v2|true|false|v2'",
      );
    });

    test('put and match return a fresh response each time', () async {
      expect(
        await run('''
          (async () => {
            const cache = await caches.open('c');
            await cache.put('/data.json', new Response('{"n":1}', { status: 201, headers: { 'x-a': '1' } }));
            const first = await cache.match('/data.json');
            log.push(first.status, first.headers.get('x-a'), await first.text());
            const second = await cache.match(new Request('/data.json'));
            log.push(await second.json().then(j => j.n), first !== second);
            log.push(String(await cache.match('/other')));
            log.push((await cache.keys()).map(r => r.url).join());
          })();
        '''),
        "'201|1|{\"n\":1}|1|true|undefined|https://site.test/data.json'",
      );
    });

    test('put replaces the entry for the same url', () async {
      expect(
        await run('''
          (async () => {
            const cache = await caches.open('c');
            await cache.put('/a', new Response('one'));
            await cache.put('/a', new Response('two'));
            log.push((await cache.keys()).length, await (await cache.match('/a')).text());
          })();
        '''),
        "'1|two'",
      );
    });

    test('match options ignore the query string', () async {
      expect(
        await run('''
          (async () => {
            const cache = await caches.open('c');
            await cache.put('/page?v=1', new Response('p'));
            log.push(String(await cache.match('/page')));
            log.push(await (await cache.match('/page', { ignoreSearch: true })).text());
            log.push((await cache.matchAll('/page', { ignoreSearch: true })).length);
            log.push(await cache.delete('/page'), await cache.delete('/page?v=1'));
          })();
        '''),
        "'undefined|p|1|false|true'",
      );
    });

    test('caches.match searches every cache in order', () async {
      expect(
        await run('''
          (async () => {
            const a = await caches.open('a');
            const b = await caches.open('b');
            await b.put('/x', new Response('from b'));
            await a.put('/x', new Response('from a'));
            log.push(await (await caches.match('/x')).text());
            log.push(await (await caches.match('/x', { cacheName: 'b' })).text());
            log.push(String(await caches.match('/nope')));
          })();
        '''),
        "'from a|from b|undefined'",
      );
    });

    test('add and addAll fetch and store, and fail on a bad status', () async {
      final requested = <String>[];
      expect(
        await run('''
          (async () => {
            const cache = await caches.open('c');
            await cache.add('/ok/one');
            await cache.addAll(['/ok/two', new Request('/ok/three')]);
            log.push((await cache.keys()).map(r => r.url.split('/').pop()).join());
            log.push(await (await cache.match('/ok/two')).text());
            try { await cache.add('/missing'); } catch (e) { log.push(e.name); }
            try { await cache.addAll(['/ok/four', '/missing']); } catch (e) { log.push(e.name); }
            log.push((await cache.keys()).length);
          })();
        ''', requested: requested),
        "'one,two,three|body of https://site.test/ok/two|TypeError|TypeError|3'",
      );
      expect(requested, contains('https://site.test/ok/one'));
    });

    test('put rejects non-GET requests, partial and used responses', () async {
      expect(
        await run('''
          (async () => {
            const cache = await caches.open('c');
            try { await cache.put(new Request('/p', { method: 'POST' }), new Response('x')); } catch (e) { log.push('post ' + e.name); }
            try { await cache.put('/p', new Response('x', { status: 206 })); } catch (e) { log.push('206 ' + e.name); }
            const used = new Response('x'); await used.text();
            try { await cache.put('/p', used); } catch (e) { log.push('used ' + e.name); }
            try { await cache.put('/p', 'not a response'); } catch (e) { log.push('type ' + e.name); }
          })();
        '''),
        "'post TypeError|206 TypeError|used TypeError|type TypeError'",
      );
    });

    test('a service-worker style cache-first lookup works', () async {
      expect(
        await run('''
          (async () => {
            async function cached(url) {
              const cache = await caches.open('assets');
              const hit = await cache.match(url);
              if (hit) return 'hit:' + await hit.text();
              const res = await fetch(url);
              await cache.put(url, res.clone());
              return 'miss:' + await res.text();
            }
            log.push(await cached('/ok/a.js'));
            log.push(await cached('/ok/a.js'));
          })();
        '''),
        "'miss:body of https://site.test/ok/a.js|hit:body of https://site.test/ok/a.js'",
      );
    });
  });
}
