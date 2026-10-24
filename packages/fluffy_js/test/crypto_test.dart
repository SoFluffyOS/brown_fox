import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

Future<void> settle(DomHarness dom) async {
  for (var round = 0; round < 4; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

void main() {
  final dom = DomHarness('<html><body></body></html>');

  test('getRandomValues fills integer typed arrays in place', () {
    expect(
      eval(
        dom,
        '(() => { const a = new Uint8Array(64); const r = crypto.getRandomValues(a); return (r === a) + ":" + a.some(x => x !== 0); })()',
      ),
      'true:true',
    );
    expect(
      eval(
        dom,
        'crypto.getRandomValues(new Uint32Array(8)).some(x => x > 255)',
      ),
      'true',
    );
  });

  test('getRandomValues rejects floats and oversized arrays', () {
    expect(
      eval(
        dom,
        '(() => { try { crypto.getRandomValues(new Float32Array(2)); } catch (e) { return e.name; } })()',
      ),
      'TypeMismatchError',
    );
    expect(
      eval(
        dom,
        '(() => { try { crypto.getRandomValues(new Uint8Array(65537)); } catch (e) { return e.name; } })()',
      ),
      'QuotaExceededError',
    );
  });

  test('randomUUID has the v4 shape', () {
    expect(
      eval(
        dom,
        '/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\$/.test(crypto.randomUUID())',
      ),
      'true',
    );
  });

  test('subtle.digest hashes text', () async {
    final page = DomHarness('<html><body></body></html>');
    page.run('''
      globalThis.out = [];
      const hex = buf => Array.from(new Uint8Array(buf), b => b.toString(16).padStart(2, '0')).join('');
      crypto.subtle.digest('SHA-256', new TextEncoder().encode('abc')).then(b => out.push(hex(b)));
      crypto.subtle.digest({ name: 'SHA-1' }, new TextEncoder().encode('abc')).then(b => out.push(hex(b)));
      crypto.subtle.digest('MD5', new Uint8Array(1)).catch(e => out.push(e.name));
    ''');
    await settle(page);
    expect(
      eval(page, 'out.join()'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad,a9993e364706816aba3e25717850c26c9cd0d89d,NotSupportedError',
    );
  });

  test('other subtle operations are not supported', () async {
    final page = DomHarness('<html><body></body></html>');
    page.run('''
      globalThis.out = [];
      crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, true, ['encrypt']).catch(e => out.push(e.name));
    ''');
    await settle(page);
    expect(eval(page, 'out.join()'), 'NotSupportedError');
    expect(eval(page, 'crypto instanceof Crypto'), 'true');
  });
}
