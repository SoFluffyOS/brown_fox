import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

Future<void> settle(DomHarness dom) async {
  for (var round = 0; round < 6; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

DomHarness page({
  Future<FetchResponse> Function(String, String, String?, Map<String, String>)?
  fetch,
  FetchResponse? Function(String, String, String?, Map<String, String>)? sync,
}) {
  final dom = DomHarness(
    '<html><body><form id="f"><input name="a" value="1"><input name="b" type="checkbox" checked value="yes">'
    '<input name="c" type="checkbox" value="no"><select name="s"><option value="x">X</option><option value="y" selected>Y</option></select>'
    '<textarea name="t">long text</textarea><input type="submit" name="go"></form></body></html>',
    baseUrl: 'https://site.test/app/index.html',
  );
  dom.runtime.window
    ..fetchHandler = fetch
    ..fetchSyncHandler = sync;
  return dom;
}

FetchResponse ok(String body, {Map<String, String> headers = const {}}) =>
    FetchResponse(status: 200, statusText: 'OK', body: body, headers: headers);

void main() {
  group('Headers', () {
    test('are case-insensitive, combine and sort', () {
      final dom = page();
      expect(
        dom.show('''
          const h = new Headers({ 'Content-Type': 'text/plain' });
          h.append('X-A', '1'); h.append('x-a', '2'); h.set('B', 'z');
          result = [h.get('content-type'), h.get('X-A'), h.has('b'), h.has('nope'),
            [...h].map(e => e.join('=')).join('&'), [...h.keys()].join()].join('|');
        '''),
        "'text/plain|1, 2|true|false|b=z&content-type=text/plain&x-a=1, 2|b,content-type,x-a'",
      );
    });

    test('forEach and delete', () {
      final dom = page();
      expect(
        dom.show('''
          const h = new Headers([['a', '1'], ['b', '2']]);
          h.delete('a'); const seen = [];
          h.forEach((v, k) => seen.push(k + v));
          result = seen.join();
        '''),
        "'b2'",
      );
    });
  });

  group('Blob and File', () {
    test('size, type, slice and text', () async {
      final dom = page();
      dom.run('''
        globalThis.b = new Blob(['hello ', new Uint8Array([119, 111]), 'rld'], { type: 'Text/Plain' });
        b.slice(6).text().then(t => { globalThis.out = t });
      ''');
      await settle(dom);
      expect(
        dom.show(
          "result = [b.size, b.type, out, b.slice(0, 5, 'x/y').type].join('|')",
        ),
        "'11|text/plain|world|x/y'",
      );
    });

    test('File has name and lastModified', () {
      final dom = page();
      expect(
        dom.show('''
          const f = new File(['abc'], 'a.txt', { type: 'text/plain', lastModified: 5 });
          result = [f.name, f.size, f.lastModified, f instanceof Blob, f instanceof File].join();
        '''),
        "'a.txt,3,5,true,true'",
      );
    });

    test('FileReader reads text, data URLs and buffers', () async {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const r = new FileReader();
        r.onloadend = () => log.push('text:' + r.result);
        r.readAsText(new Blob(['héllo']));
        const d = new FileReader();
        d.onload = () => log.push(d.result);
        d.readAsDataURL(new Blob(['hi'], { type: 'text/plain' }));
        const a = new FileReader();
        a.addEventListener('load', e => log.push(a.result.byteLength + ':' + (e.target === a)));
        a.readAsArrayBuffer(new Blob(['abcd']));
      ''');
      await settle(dom);
      expect(
        dom.show("result = log.join('|')"),
        "'text:héllo|data:text/plain;base64,aGk=|4:true'",
      );
    });
  });

  group('FormData', () {
    test('append, get, set and iteration', () {
      final dom = page();
      expect(
        dom.show('''
          const f = new FormData();
          f.append('a', '1'); f.append('a', '2'); f.append('b', 'x');
          f.set('b', 'y'); f.delete('zz');
          result = [f.get('a'), f.getAll('a').join('+'), f.get('b'), f.has('a'), f.get('none'),
            [...f.entries()].map(e => e.join('=')).join('&')].join('|');
        '''),
        "'1|1+2|y|true||a=1&a=2&b=y'",
      );
    });

    test('reads a form element', () {
      final dom = page();
      expect(
        dom.show('''
          const f = new FormData(document.getElementById('f'));
          result = [...f].map(e => e.join('=')).join('&');
        '''),
        "'a=1&b=yes&s=y&t=long text'",
      );
    });

    test('files and blobs become File entries', () {
      final dom = page();
      expect(
        dom.show('''
          const f = new FormData();
          f.append('up', new Blob(['zz'], { type: 'a/b' }), 'name.bin');
          const v = f.get('up');
          result = [v instanceof File, v.name, v.size, v.type].join();
        '''),
        "'true,name.bin,2,a/b'",
      );
    });

    test('multipart round trip through Response', () async {
      final dom = page();
      dom.run('''
        const f = new FormData();
        f.append('k', 'v'); f.append('f', new File(['data'], 'x.txt', { type: 'text/plain' }));
        const r = new Response(f);
        globalThis.type = r.headers.get('content-type');
        r.clone().text().then(t => { globalThis.raw = t });
        r.formData().then(g => { globalThis.back = [g.get('k'), g.get('f').name, g.get('f').size].join() });
      ''');
      await settle(dom);
      expect(
        dom.show("result = type.startsWith('multipart/form-data; boundary=')"),
        'true',
      );
      expect(
        dom.show(
          "result = raw.includes('Content-Disposition: form-data; name=\"k\"')",
        ),
        'true',
      );
      expect(dom.show('result = back'), "'v,x.txt,4'");
    });
  });

  group('Request and Response', () {
    test('Response bodies and helpers', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        const r = new Response('{"a":1}', { status: 201, statusText: 'Made', headers: { 'X-T': 'q' } });
        out.push([r.status, r.ok, r.statusText, r.headers.get('x-t'), r.headers.get('content-type'), r.bodyUsed].join());
        r.json().then(j => { out.push(j.a + ':' + r.bodyUsed); return r.text(); })
          .catch(e => out.push(e.name));
        Response.json({ z: 2 }).text().then(t => out.push(t));
        out.push(Response.error().type + Response.error().status);
        try { new Response('', { status: 100 }) } catch (e) { out.push(e.name) }
        out.push(Response.redirect('/x', 301).headers.get('location'));
      ''');
      await settle(dom);
      expect(
        dom.show("result = out.join('|')"),
        "'201,true,Made,q,text/plain;charset=UTF-8,false|error0|RangeError|https://site.test/x|1:true|{\"z\":2}|TypeError'",
      );
    });

    test('Request builds from a URL and init', () {
      final dom = page();
      expect(
        dom.show('''
          const r = new Request('/api?x=1', { method: 'post', body: '{"a":1}', headers: { 'Content-Type': 'application/json' } });
          const c = r.clone();
          result = [r.url, r.method, r.headers.get('content-type'), c.method, r.credentials, r.signal.aborted,
            r instanceof Request].join();
        '''),
        "'https://site.test/api?x=1,POST,application/json,POST,same-origin,false,true'",
      );
    });

    test('body streams give chunks', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        const r = new Response('abc');
        const reader = r.body.getReader();
        reader.read().then(a => { out.push(a.done + ':' + a.value.length); return reader.read(); })
          .then(b => out.push(String(b.done)));
      ''');
      await settle(dom);
      expect(dom.show("result = out.join('|')"), "'false:3|true'");
    });

    test('ReadableStream from a source', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        const s = new ReadableStream({ start(c) { c.enqueue('a'); c.enqueue('b'); c.close(); } });
        const reader = s.getReader();
        (async () => {})();
        reader.read().then(a => { out.push(a.value); return reader.read(); })
          .then(b => { out.push(b.value); return reader.read(); })
          .then(c => out.push(String(c.done)));
      ''');
      await settle(dom);
      expect(dom.show("result = out.join()"), "'a,b,true'");
    });
  });

  group('fetch', () {
    test('GET resolves a Response with json, text and headers', () async {
      final seen = <String>[];
      final dom = page(
        fetch: (url, method, body, headers) async {
          seen.add('$method $url');
          return ok('{"n":5}', headers: {'content-type': 'application/json'});
        },
      );
      dom.run('''
        globalThis.out = [];
        fetch('/data.json').then(r => { out.push(r.status + r.headers.get('content-type') + r.url); return r.json(); })
          .then(j => out.push(j.n));
      ''');
      await settle(dom);
      expect(seen, ['GET https://site.test/data.json']);
      expect(
        dom.show("result = out.join('|')"),
        "'200application/jsonhttps://site.test/data.json|5'",
      );
    });

    test('POST sends the body and headers', () async {
      String? sent;
      Map<String, String>? sentHeaders;
      final dom = page(
        fetch: (url, method, body, headers) async {
          sent = '$method:$body';
          sentHeaders = headers;
          return ok('done');
        },
      );
      dom.run('''
        fetch('/submit', { method: 'POST', body: JSON.stringify({ a: 1 }), headers: { 'Content-Type': 'application/json' } })
          .then(r => r.text()).then(t => { globalThis.out = t });
      ''');
      await settle(dom);
      expect(sent, 'POST:{"a":1}');
      expect(sentHeaders?['content-type'], 'application/json');
      expect(dom.show('result = out'), "'done'");
    });

    test('URLSearchParams and FormData bodies set content types', () async {
      Map<String, String>? headers0;
      final dom = page(
        fetch: (u, m, b, h) async {
          headers0 = h;
          return ok('');
        },
      );
      dom.run(
        "fetch('/x', { method: 'POST', body: new URLSearchParams({ a: '1 2' }) });",
      );
      await settle(dom);
      expect(
        headers0?['content-type'],
        'application/x-www-form-urlencoded;charset=UTF-8',
      );
    });

    test('a failing handler rejects with TypeError', () async {
      final dom = page(
        fetch: (u, m, b, h) async => throw StateError('offline'),
      );
      dom.run(
        "fetch('/x').catch(e => { globalThis.out = e.name + ':' + e.message });",
      );
      await settle(dom);
      expect(dom.show('result = out'), "'TypeError:Failed to fetch'");
    });

    test('abort rejects with AbortError', () async {
      final dom = page(
        fetch: (u, m, b, h) => Future<FetchResponse>.delayed(
          const Duration(milliseconds: 20),
          () => ok('late'),
        ),
      );
      dom.run('''
        const c = new AbortController();
        fetch('/slow', { signal: c.signal }).catch(e => { globalThis.out = e.name });
        c.abort();
      ''');
      await settle(dom);
      expect(dom.show('result = out'), "'AbortError'");
    });

    test('an already aborted signal rejects at once', () async {
      final dom = page(fetch: (u, m, b, h) async => ok(''));
      dom.run(
        "fetch('/x', { signal: AbortSignal.abort() }).catch(e => { globalThis.out = e.name });",
      );
      await settle(dom);
      expect(dom.show('result = out'), "'AbortError'");
    });

    test('data URLs and blob URLs are served in the engine', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        fetch('data:text/plain;base64,aGVsbG8=').then(r => r.text()).then(t => out.push(t));
        fetch('data:,hi%20there').then(r => r.text()).then(t => out.push(t));
        const url = URL.createObjectURL(new Blob(['from blob'], { type: 'text/plain' }));
        out.push(url.startsWith('blob:'));
        fetch(url).then(r => r.text()).then(t => out.push(t));
      ''');
      await settle(dom);
      expect(
        dom.show("result = out.join('|')"),
        "'true|hello|hi there|from blob'",
      );
    });

    test('binary responses keep their bytes', () async {
      final bytes = Uint8List.fromList([0, 255, 128, 7]);
      final dom = page(
        fetch: (u, m, b, h) async =>
            FetchResponse(status: 200, body: '', bodyBytes: bytes),
      );
      dom.run('''
        fetch('/img.png').then(r => r.arrayBuffer()).then(b => { globalThis.out = Array.from(new Uint8Array(b)).join() });
        fetch('/img.png').then(r => r.blob()).then(b => { globalThis.type = b.type + b.size });
      ''');
      await settle(dom);
      expect(dom.show('result = out'), "'0,255,128,7'");
      expect(dom.show('result = type'), "'image/png4'");
    });

    test('without a handler fetch rejects', () async {
      final dom = page();
      dom.run("fetch('/x').catch(e => { globalThis.out = e.name });");
      await settle(dom);
      expect(dom.show('result = out'), "'TypeError'");
    });
  });

  group('XMLHttpRequest', () {
    test('async GET fires states and events in order', () async {
      final dom = page(
        fetch: (u, m, b, h) async => ok(
          '{"v":1}',
          headers: {'Content-Type': 'application/json', 'X-One': '1'},
        ),
      );
      dom.run('''
        globalThis.log = [];
        const x = new XMLHttpRequest();
        x.onreadystatechange = () => log.push('s' + x.readyState);
        x.onloadstart = () => log.push('loadstart');
        x.onload = () => log.push('load:' + x.status);
        x.onloadend = () => log.push('loadend');
        x.addEventListener('progress', () => log.push('progress'));
        x.open('GET', '/a.json');
        x.send();
        globalThis.x = x;
      ''');
      await settle(dom);
      expect(
        dom.show("result = log.join()"),
        "'s1,loadstart,s2,s3,progress,s4,load:200,loadend'",
      );
      expect(
        dom.show(
          "result = [x.responseText, x.getResponseHeader('x-one'), x.getAllResponseHeaders().includes('x-one: 1'), x.responseURL].join('|')",
        ),
        "'{\"v\":1}|1|true|https://site.test/a.json'",
      );
    });

    test('responseType json, arraybuffer and blob', () async {
      final dom = page(fetch: (u, m, b, h) async => ok('{"v":2}'));
      dom.run('''
        globalThis.out = [];
        for (const type of ['json', 'arraybuffer', 'blob']) {
          const x = new XMLHttpRequest();
          x.open('GET', '/a'); x.responseType = type;
          x.onload = () => out.push(type + ':' + (type === 'json' ? x.response.v : type === 'arraybuffer' ? x.response.byteLength : x.response.size));
          x.send();
        }
      ''');
      await settle(dom);
      expect(
        dom.show("result = out.sort().join()"),
        "'arraybuffer:7,blob:7,json:2'",
      );
    });

    test('POST sends headers and body', () async {
      String? sent;
      final dom = page(
        fetch: (u, m, b, h) async {
          sent = '$m $u $b ${h['x-token']}';
          return ok('');
        },
      );
      dom.run(
        "const x = new XMLHttpRequest(); x.open('POST', '/p'); x.setRequestHeader('X-Token', 'abc'); x.send('payload');",
      );
      await settle(dom);
      expect(sent, 'POST https://site.test/p payload abc');
    });

    test('network failure fires error and loadend', () async {
      final dom = page(fetch: (u, m, b, h) async => throw StateError('x'));
      dom.run('''
        globalThis.log = [];
        const x = new XMLHttpRequest();
        x.onerror = () => log.push('error');
        x.onloadend = () => log.push('loadend' + x.status + x.readyState);
        x.open('GET', '/x'); x.send();
      ''');
      await settle(dom);
      expect(dom.show("result = log.join()"), "'error,loadend04'");
    });

    test('abort fires abort and resets', () async {
      final dom = page(
        fetch: (u, m, b, h) => Future<FetchResponse>.delayed(
          const Duration(milliseconds: 20),
          () => ok('late'),
        ),
      );
      dom.run('''
        globalThis.log = [];
        const x = new XMLHttpRequest();
        x.onabort = () => log.push('abort');
        x.onload = () => log.push('load');
        x.open('GET', '/x'); x.send(); x.abort();
        log.push('state' + x.readyState);
      ''');
      await settle(dom);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await settle(dom);
      expect(dom.show("result = log.join()"), "'abort,state0'");
    });

    test('synchronous requests use the sync handler', () {
      final dom = page(sync: (u, m, b, h) => ok('sync body'));
      expect(
        dom.show(
          "const x = new XMLHttpRequest(); x.open('GET', '/s', false); x.send(); result = x.status + x.responseText + x.readyState;",
        ),
        "'200sync body4'",
      );
    });

    test('timeout fires timeout', () async {
      final dom = page(
        fetch: (u, m, b, h) => Future<FetchResponse>.delayed(
          const Duration(seconds: 5),
          () => ok('never'),
        ),
      );
      dom.run('''
        globalThis.log = [];
        const x = new XMLHttpRequest();
        x.timeout = 30; x.ontimeout = () => log.push('timeout');
        x.open('GET', '/x'); x.send();
      ''');
      dom.advance(50);
      await settle(dom);
      expect(dom.show("result = log.join()"), "'timeout'");
    });

    test('constants and instance checks', () {
      final dom = page();
      expect(
        dom.show(
          "const x = new XMLHttpRequest(); result = [XMLHttpRequest.DONE, x.readyState, x instanceof EventTarget, typeof x.upload.addEventListener].join()",
        ),
        "'4,0,true,function'",
      );
    });
  });
}
