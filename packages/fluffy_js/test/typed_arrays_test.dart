import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

Object? value(String source) => JsHarness().run(source);

void main() {
  group('ArrayBuffer and typed arrays', () {
    test('a buffer has a length and slices', () {
      expect(value('result = new ArrayBuffer(8).byteLength;'), 8);
      expect(
        value(
          'const b = new Uint8Array([1,2,3,4]).buffer; result = b.slice(1, 3).byteLength;',
        ),
        2,
      );
      expect(
        value(
          'result = ArrayBuffer.isView(new Uint8Array(1)) + "," + ArrayBuffer.isView({});',
        ),
        'true,false',
      );
    });

    test('elements wrap, clamp and round by kind', () {
      expect(
        value(
          'const a = new Uint8Array(2); a[0] = 257; a[1] = -1; result = a.join();',
        ),
        '1,255',
      );
      expect(
        value(
          'const a = new Int8Array(2); a[0] = 128; a[1] = 255; result = a.join();',
        ),
        '-128,-1',
      );
      expect(
        value(
          'const a = new Uint8ClampedArray(4); a[0] = 300; a[1] = -5; a[2] = 1.5; a[3] = 2.5; result = a.join();',
        ),
        '255,0,2,2',
      );
      expect(
        value(
          'const a = new Int32Array(2); a[0] = 2147483648; a[1] = 1e10; result = a.join();',
        ),
        '-2147483648,1410065408',
      );
      expect(
        value(
          'const a = new Float32Array(1); a[0] = 0.1; result = a[0] === 0.1;',
        ),
        false,
      );
      expect(value('const a = new Float64Array([0.1]); result = a[0];'), 0.1);
      expect(
        value('const a = new Uint8Array(1); a[0] = NaN; result = a[0];'),
        0,
      );
    });

    test('views over one buffer share bytes', () {
      expect(
        value(
          'const b = new ArrayBuffer(8); const w = new Uint32Array(b); const y = new Uint8Array(b); '
          'w[0] = 0x04030201; result = y.slice(0, 4).join();',
        ),
        '1,2,3,4',
      );
      expect(
        value(
          'const b = new ArrayBuffer(8); result = new Uint16Array(b, 2, 2).length;',
        ),
        2,
      );
      expect(
        value(
          'try { new Uint16Array(new ArrayBuffer(8), 1); result = "no"; } catch (e) { result = e.name; }',
        ),
        'RangeError',
      );
    });

    test('construction from arrays, lengths and other typed arrays', () {
      expect(value('result = new Uint8Array(3).length;'), 3);
      expect(value('result = new Uint16Array([1, 2, 3]).join();'), '1,2,3');
      expect(
        value('result = new Uint8Array(new Uint16Array([1, 258])).join();'),
        '1,2',
      );
      expect(
        value('result = Uint8Array.from([1, 2, 3], x => x * 2).join();'),
        '2,4,6',
      );
      expect(value('result = Uint8Array.of(7, 8).join();'), '7,8');
      expect(
        value(
          'result = Float32Array.BYTES_PER_ELEMENT + "," + new Int16Array(1).BYTES_PER_ELEMENT;',
        ),
        '4,2',
      );
      expect(value('result = new Uint8Array(new Set([1, 2])).join();'), '1,2');
    });

    test('array style methods', () {
      expect(
        value('result = new Uint8Array([3, 1, 2]).sort().join();'),
        '1,2,3',
      );
      expect(
        value('result = new Float64Array([10, 9, 1]).sort().join();'),
        '1,9,10',
      );
      expect(
        value('result = new Uint8Array([1, 2, 3]).map(x => x * 2).join();'),
        '2,4,6',
      );
      expect(
        value(
          'result = new Uint8Array([1, 2, 3, 4]).filter(x => x % 2 == 0).join();',
        ),
        '2,4',
      );
      expect(
        value('result = new Uint8Array([1, 2, 3]).reduce((a, b) => a + b);'),
        6,
      );
      expect(
        value(
          'result = new Uint8Array([1, 2, 3]).indexOf(2) + "," + new Uint8Array([1]).includes(5);',
        ),
        '1,false',
      );
      expect(
        value('result = new Uint8Array([1, 2, 3]).reverse().join();'),
        '3,2,1',
      );
      expect(
        value(
          'const a = new Uint8Array(4); a.fill(7, 1, 3); result = a.join();',
        ),
        '0,7,7,0',
      );
      expect(
        value(
          'const a = new Uint8Array(4); a.set([1, 2], 1); result = a.join();',
        ),
        '0,1,2,0',
      );
      expect(
        value(
          'const a = new Uint8Array([1,2,3,4]); const s = a.subarray(1, 3); s[0] = 9; result = a.join();',
        ),
        '1,9,3,4',
      );
      expect(value('result = new Uint8Array([1,2,3]).at(-1);'), 3);
      expect(value('result = new Uint8Array([5, 6]).find(x => x > 5);'), 6);
      expect(value('result = [...new Uint8Array([1, 2])].join();'), '1,2');
      expect(
        value(
          'let s = 0; for (const v of new Uint8Array([4, 5])) s += v; result = s;',
        ),
        9,
      );
      expect(
        value(
          'const o = []; new Uint8Array([4, 5]).forEach((v, i) => o.push(i + ":" + v)); result = o.join();',
        ),
        '0:4,1:5',
      );
      expect(value('result = Array.from(new Uint8Array([1, 2])).length;'), 2);
      expect(
        value(
          'const it = new Uint8Array([8]).values(); const a = it.next(); result = a.value + "," + it.next().done;',
        ),
        '8,true',
      );
      expect(
        value('result = Object.prototype.toString.call(new Uint8Array(1));'),
        '[object Uint8Array]',
      );
      expect(value('result = Object.keys(new Uint8Array(2)).join();'), '0,1');
      expect(
        value('result = JSON.stringify(new Uint8Array([1, 2]));'),
        '{"0":1,"1":2}',
      );
    });

    test('console shows typed arrays and buffers', () {
      expect(
        JsHarness().show('result = new Uint8Array([1, 2, 3]);'),
        'Uint8Array(3) [ 1, 2, 3 ]',
      );
      expect(
        JsHarness().show('result = new ArrayBuffer(4);'),
        'ArrayBuffer { byteLength: 4 }',
      );
    });

    test('out of range access', () {
      expect(
        value(
          'const a = new Uint8Array(2); a[5] = 1; result = a[5] + "," + a.length;',
        ),
        'undefined,2',
      );
      expect(value('result = 1 in new Uint8Array(2);'), true);
    });

    test('calling a constructor without new throws', () {
      expect(
        value(
          'try { Uint8Array(2); result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
    });
  });

  group('DataView', () {
    test('reads and writes with byte order', () {
      expect(
        value(
          'const d = new DataView(new ArrayBuffer(8)); d.setUint16(0, 0x0102); '
          'result = d.getUint8(0) + "," + d.getUint8(1) + "," + d.getUint16(0, true);',
        ),
        '1,2,513',
      );
      expect(
        value(
          'const d = new DataView(new ArrayBuffer(8)); d.setFloat64(0, 1.5); result = d.getFloat64(0);',
        ),
        1.5,
      );
      expect(
        value(
          'const d = new DataView(new ArrayBuffer(4)); d.setInt32(0, -2, true); result = d.getInt32(0, true);',
        ),
        -2,
      );
      expect(
        value(
          'const d = new DataView(new ArrayBuffer(4)); d.setInt8(0, -1); result = d.getUint8(0);',
        ),
        255,
      );
      expect(
        value(
          'try { new DataView(new ArrayBuffer(2)).getUint32(0); result = "no"; } catch (e) { result = e.name; }',
        ),
        'RangeError',
      );
    });
  });

  group('TextEncoder and TextDecoder', () {
    test('utf-8 round trip', () {
      expect(
        value('result = new TextEncoder().encode("hé€").join();'),
        '104,195,169,226,130,172',
      );
      expect(
        value(
          'result = new TextDecoder().decode(new Uint8Array([104, 195, 169]));',
        ),
        'hé',
      );
      expect(value('result = new TextDecoder("utf-8").encoding;'), 'utf-8');
      expect(
        value(
          'const e = new TextEncoder(); const t = "日本語😀"; '
          'result = new TextDecoder().decode(e.encode(t)) === t;',
        ),
        true,
      );
    });

    test('other encodings and views', () {
      expect(
        value(
          'result = new TextDecoder("latin1").decode(new Uint8Array([233]));',
        ),
        'é',
      );
      expect(
        value(
          'result = new TextDecoder("utf-16le").decode(new Uint8Array([104, 0, 105, 0]));',
        ),
        'hi',
      );
      expect(
        value(
          'const u = new Uint8Array([0, 104, 105]); result = new TextDecoder().decode(u.subarray(1));',
        ),
        'hi',
      );
      expect(
        value(
          'result = new TextDecoder().decode(new Uint8Array([0xEF, 0xBB, 0xBF, 104]).buffer);',
        ),
        'h',
      );
      expect(
        value(
          'try { new TextDecoder("nope"); result = "no"; } catch (e) { result = e.name; }',
        ),
        'RangeError',
      );
    });

    test('encodeInto fills a buffer', () {
      expect(
        value(
          'const out = new Uint8Array(4); const r = new TextEncoder().encodeInto("héllo", out); '
          'result = r.read + "," + r.written + "," + out.join();',
        ),
        '3,4,104,195,169,108',
      );
    });
  });
}
