import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

void main() {
  final dom = DomHarness('<html><body></body></html>');

  test('regular expressions keep source and flags', () {
    expect(eval(dom, 'structuredClone(/a+/gi).flags'), 'gi');
    expect(eval(dom, 'structuredClone(/a+/gi).source'), 'a+');
    expect(eval(dom, 'structuredClone(/a/g) instanceof RegExp'), 'true');
  });

  test('typed arrays and buffers are copied', () {
    expect(
      eval(
        dom,
        '(() => { const a = new Uint8Array([1, 2, 3]); const c = structuredClone(a); a[0] = 9; return c.join() + (c instanceof Uint8Array); })()',
      ),
      '1,2,3true',
    );
    expect(
      eval(dom, 'structuredClone(new Float32Array([1.5])).constructor.name'),
      'Float32Array',
    );
    expect(
      eval(dom, 'structuredClone(new ArrayBuffer(4)).byteLength'),
      '4',
    );
    expect(
      eval(
        dom,
        '(() => { const b = new ArrayBuffer(8); const v = new Uint8Array(b, 2, 4); const c = structuredClone(v); return c.byteOffset + ":" + c.length + ":" + c.buffer.byteLength; })()',
      ),
      '2:4:8',
    );
  });

  test('views sharing a buffer still share it after the copy', () {
    expect(
      eval(
        dom,
        '(() => { const b = new ArrayBuffer(4); const c = structuredClone({ x: new Uint8Array(b), y: new Uint8Array(b) }); c.x[0] = 7; return c.y[0]; })()',
      ),
      '7',
    );
  });

  test('transfer detaches the source buffer', () {
    expect(
      eval(
        dom,
        '(() => { const a = new ArrayBuffer(8); const c = structuredClone(a, { transfer: [a] }); return a.byteLength + ":" + c.byteLength; })()',
      ),
      '0:8',
    );
  });

  test('errors keep message, name and cause', () {
    expect(eval(dom, "structuredClone(new Error('x')).message"), 'x');
    expect(
      eval(dom, "structuredClone(new TypeError('x')) instanceof TypeError"),
      'true',
    );
    expect(
      eval(dom, "structuredClone(new RangeError('x', { cause: 'c' })).cause"),
      'c',
    );
  });

  test('boxed primitives stay boxed', () {
    expect(
      eval(dom, 'structuredClone(new Boolean(true)) instanceof Boolean'),
      'true',
    );
    expect(eval(dom, 'structuredClone(new Number(4)).valueOf()'), '4');
    expect(eval(dom, "structuredClone(new String('s')).valueOf()"), 's');
  });

  test('symbols and functions throw DataCloneError', () {
    expect(
      eval(
        dom,
        '(() => { try { structuredClone(Symbol("s")); } catch (e) { return e.name; } })()',
      ),
      'DataCloneError',
    );
    expect(
      eval(
        dom,
        '(() => { try { structuredClone({ f() {} }); } catch (e) { return e.name; } })()',
      ),
      'DataCloneError',
    );
  });

  test('cycles and shared references survive', () {
    expect(
      eval(
        dom,
        '(() => { const o = {}; o.self = o; const c = structuredClone(o); return c.self === c && c !== o; })()',
      ),
      'true',
    );
    expect(
      eval(
        dom,
        '(() => { const s = {}; const c = structuredClone([s, s]); return c[0] === c[1]; })()',
      ),
      'true',
    );
  });

  test('class instances become plain objects', () {
    expect(
      eval(
        dom,
        '(() => { class P { constructor() { this.n = 1; } get g() { return 2; } } const c = structuredClone(new P()); return Object.getPrototypeOf(c) === Object.prototype && c.n + ":" + c.g; })()',
      ),
      '1:undefined',
    );
  });
}
