import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

Future<void> settle(DomHarness dom) async {
  for (var round = 0; round < 8; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

DomHarness page() => DomHarness('<html><body></body></html>');

void main() {
  test('a WritableStream hands chunks to its sink in order', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const ws = new WritableStream({
        write(chunk) { out.push('w' + chunk); },
        close() { out.push('closed'); },
      });
      const w = ws.getWriter();
      w.write(1); w.write(2);
      w.close().then(() => out.push('done'));
      out.push(ws.locked);
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), 'w1,true,w2,closed,done');
  });

  test('writing after close rejects', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const w = new WritableStream().getWriter();
      w.close();
      w.write(1).catch(e => out.push(e.name));
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), 'TypeError');
  });

  test('a second writer needs the lock released', () {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const ws = new WritableStream();
      const w = ws.getWriter();
      try { ws.getWriter(); } catch (e) { out.push(e.name); }
      w.releaseLock();
      ws.getWriter();
      out.push(ws.locked);
    ''');
    expect(eval(dom, 'out.join()'), 'TypeError,true');
  });

  test('TransformStream transforms what is written to it', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const ts = new TransformStream({
        transform(chunk, controller) { controller.enqueue(chunk * 2); },
        flush(controller) { controller.enqueue('end'); },
      });
      const w = ts.writable.getWriter();
      const r = ts.readable.getReader();
      w.write(1); w.write(2); w.close();
      (async () => {
        for (;;) { const { value, done } = await r.read(); if (done) break; out.push(value); }
        out.push('finished');
      })();
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), '2,4,end,finished');
  });

  test('pipeThrough chains a readable through a transform', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const source = new ReadableStream({
        start(c) { c.enqueue('a'); c.enqueue('b'); c.close(); },
      });
      const upper = new TransformStream({
        transform(chunk, controller) { controller.enqueue(chunk.toUpperCase()); },
      });
      (async () => {
        const reader = source.pipeThrough(upper).getReader();
        for (;;) { const { value, done } = await reader.read(); if (done) break; out.push(value); }
        out.push('end');
      })();
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), 'A,B,end');
  });

  test('pipeTo writes every chunk and closes the destination', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const source = new ReadableStream({
        start(c) { c.enqueue(1); c.enqueue(2); c.close(); },
      });
      source.pipeTo(new WritableStream({
        write(chunk) { out.push(chunk); },
        close() { out.push('closed'); },
      })).then(() => out.push('resolved'));
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), '1,2,closed,resolved');
  });

  test('TextEncoderStream and TextDecoderStream round trip', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const source = new ReadableStream({
        start(c) { c.enqueue('h\\u00e9llo '); c.enqueue('w\\u00f6rld'); c.close(); },
      });
      (async () => {
        const reader = source.pipeThrough(new TextEncoderStream()).pipeThrough(new TextDecoderStream()).getReader();
        let text = '';
        for (;;) { const { value, done } = await reader.read(); if (done) break; text += value; }
        out.push(text);
      })();
    ''');
    await settle(dom);
    expect(eval(dom, 'out[0]'), 'héllo wörld');
  });

  test('TextDecoderStream keeps a character split across chunks', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      const bytes = new TextEncoder().encode('\\u20ac');
      const source = new ReadableStream({
        start(c) { c.enqueue(bytes.slice(0, 1)); c.enqueue(bytes.slice(1)); c.close(); },
      });
      (async () => {
        const reader = source.pipeThrough(new TextDecoderStream()).getReader();
        let text = '';
        for (;;) { const { value, done } = await reader.read(); if (done) break; text += value; }
        out.push(text);
      })();
    ''');
    await settle(dom);
    expect(eval(dom, 'out[0]'), '€');
  });

  test('queuing strategies and stream classes exist', () {
    final dom = page();
    expect(
      eval(dom, 'new CountQueuingStrategy({ highWaterMark: 3 }).highWaterMark'),
      '3',
    );
    expect(
      eval(
        dom,
        'new ByteLengthQueuingStrategy({ highWaterMark: 1 }).size(new Uint8Array(5))',
      ),
      '5',
    );
    expect(
      eval(
        dom,
        'new Response("x").body.getReader() instanceof ReadableStreamDefaultReader',
      ),
      'true',
    );
    expect(eval(dom, 'typeof ReadableStream.from'), 'function');
  });

  test('ReadableStream.from reads an iterable', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      (async () => { for await (const v of ReadableStream.from([1, 2, 3])) out.push(v); })();
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), '1,2,3');
  });

  test('TextDecoder decodes in streaming mode and reports windows-1252', () {
    final dom = page();
    expect(
      eval(
        dom,
        '(() => { const d = new TextDecoder(); const b = new TextEncoder().encode("\\u20ac"); return d.decode(b.slice(0, 2), { stream: true }) + "|" + d.decode(b.slice(2)); })()',
      ),
      '|€',
    );
    expect(eval(dom, "new TextDecoder('latin1').encoding"), 'windows-1252');
    expect(
      eval(
        dom,
        'new TextDecoder("utf-8", { ignoreBOM: true }).decode(new Uint8Array([0xEF, 0xBB, 0xBF, 97])).length',
      ),
      '2',
    );
    expect(
      eval(
        dom,
        'new TextDecoder().decode(new Uint8Array([0xEF, 0xBB, 0xBF, 97])).length',
      ),
      '1',
    );
  });
}
