import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Each program is a function expression returning a string, with what V8
/// gives for it.
const List<(String, String, String)> _cases = [
  (
    'basic',
    r'''(function(){ try { var a = new BigInt64Array(3); return [a.length, a.byteLength, a[0], typeof a[0], BigInt64Array.BYTES_PER_ELEMENT, a.BYTES_PER_ELEMENT, Object.prototype.toString.call(a)].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'3,24,0,bigint,8,8,[object BigInt64Array]',
  ),
  (
    'unsigned-basic',
    r'''(function(){ try { var a = new BigUint64Array(2); return [a.length, a.byteLength, typeof a[1], BigUint64Array.BYTES_PER_ELEMENT].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,16,bigint,8',
  ),
  (
    'store-read',
    r'''(function(){ try { var a = new BigInt64Array(2); a[0] = 5n; a[1] = -7n; return [a[0], a[1], a[2]].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'5,-7,',
  ),
  (
    'wrap-signed',
    r'''(function(){ try { var a = new BigInt64Array(3); a[0] = 2n**63n; a[1] = 2n**64n + 3n; a[2] = -(2n**63n) - 1n; return a.join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'-9223372036854775808,3,9223372036854775807',
  ),
  (
    'wrap-unsigned',
    r'''(function(){ try { var a = new BigUint64Array(3); a[0] = -1n; a[1] = 2n**64n; a[2] = 2n**64n + 5n; return a.join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'18446744073709551615,0,5',
  ),
  (
    'number-rejected',
    r'''(function(){ try { var a = new BigInt64Array(1); a[0] = 5; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert 5 to a BigInt',
  ),
  (
    'undefined-rejected',
    r'''(function(){ try { var a = new BigInt64Array(1); a[0] = undefined; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert undefined to a BigInt',
  ),
  (
    'string-accepted',
    r'''(function(){ try { var a = new BigInt64Array(2); a[0] = '12'; a[1] = true; return a.join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'12,1',
  ),
  (
    'string-bad',
    r'''(function(){ try { var a = new BigInt64Array(1); a[0] = 'abc'; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'SyntaxError:Cannot convert abc to a BigInt',
  ),
  (
    'valueof-object',
    r'''(function(){ try { var a = new BigInt64Array(1); a[0] = { valueOf(){ return 3n; } }; return a[0]; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'3',
  ),
  (
    'from-list',
    r'''(function(){ try { return new BigInt64Array([1n, 2n, 3n]).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,2,3',
  ),
  (
    'from-numbers-rejected',
    r'''(function(){ try { return new BigInt64Array([1, 2]).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert 1 to a BigInt',
  ),
  (
    'from-typed-mixed',
    r'''(function(){ try { return new BigInt64Array(new Int8Array(2)).length; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot mix BigInt and other types, use explicit conversions',
  ),
  (
    'from-big-typed',
    r'''(function(){ try { return new BigUint64Array(new BigInt64Array([-1n, 2n])).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'18446744073709551615,2',
  ),
  (
    'static-from',
    r'''(function(){ try { return BigInt64Array.from([1n, 2n]).join() + '|' + BigInt64Array.of(5n, 6n).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,2|5,6',
  ),
  (
    'static-from-map',
    r'''(function(){ try { return BigUint64Array.from([1n, 2n], x => x * 2n).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,4',
  ),
  (
    'map',
    r'''(function(){ try { return new BigInt64Array([1n,2n]).map(x => x * 3n).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'3,6',
  ),
  (
    'map-number-rejected',
    r'''(function(){ try { return new BigInt64Array([1n,2n]).map(x => 1).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert 1 to a BigInt',
  ),
  (
    'filter',
    r'''(function(){ try { return new BigInt64Array([1n,2n,3n,4n]).filter(x => x % 2n === 0n).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,4',
  ),
  (
    'reduce',
    r'''(function(){ try { return new BigInt64Array([1n,2n,3n]).reduce((a, b) => a + b, 0n); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'6',
  ),
  (
    'join-sep',
    r'''(function(){ try { return new BigUint64Array([1n,2n,3n]).join('-'); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1-2-3',
  ),
  (
    'tostring',
    r'''(function(){ try { return String(new BigInt64Array([10n, 20n])); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'10,20',
  ),
  (
    'indexof',
    r'''(function(){ try { var a = new BigInt64Array([1n,2n,3n]); return [a.indexOf(2n), a.indexOf(2), a.lastIndexOf(3n), a.includes(3n), a.includes(3)].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,-1,2,true,false',
  ),
  (
    'sort',
    r'''(function(){ try { return new BigInt64Array([3n, -1n, 2n]).sort().join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'-1,2,3',
  ),
  (
    'sort-unsigned',
    r'''(function(){ try { return new BigUint64Array([3n, 1n, 2n]).sort((a, b) => (a < b ? 1 : a > b ? -1 : 0)).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'3,2,1',
  ),
  (
    'reverse',
    r'''(function(){ try { return new BigInt64Array([1n,2n,3n]).reverse().join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'3,2,1',
  ),
  (
    'slice-subarray',
    r'''(function(){ try { var a = new BigInt64Array([1n,2n,3n,4n]); return a.slice(1,3).join() + '|' + a.subarray(2).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,3|3,4',
  ),
  (
    'fill',
    r'''(function(){ try { return new BigInt64Array(3).fill(7n).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'7,7,7',
  ),
  (
    'fill-number',
    r'''(function(){ try { return new BigInt64Array(3).fill(7).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert 7 to a BigInt',
  ),
  (
    'set',
    r'''(function(){ try { var a = new BigInt64Array(4); a.set(new BigInt64Array([1n, 2n]), 1); a.set([9n], 3); return a.join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'0,1,2,9',
  ),
  (
    'set-mixed',
    r'''(function(){ try { var a = new BigInt64Array(2); a.set(new Int8Array([1])); return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot mix BigInt and other types, use explicit conversions',
  ),
  (
    'at-find',
    r'''(function(){ try { var a = new BigInt64Array([5n, 6n, 7n]); return [a.at(-1), a.find(x => x > 5n), a.findIndex(x => x === 7n), a.findLast(x => x < 7n), a.some(x => x === 5n), a.every(x => x > 0n)].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'7,6,2,6,true,true',
  ),
  (
    'foreach-entries',
    r'''(function(){ try { var out = []; var a = new BigInt64Array([1n, 2n]); a.forEach((v, i) => out.push(typeof v + i)); for (const [i, v] of a.entries()) out.push(i + '=' + v); for (const v of a) out.push(v); return out.join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'bigint0,bigint1,0=1,1=2,1,2',
  ),
  (
    'spread-from',
    r'''(function(){ try { var a = new BigUint64Array([1n, 2n]); return [...a].join() + '|' + Array.from(a).length + '|' + typeof [...a][0]; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,2|2|bigint',
  ),
  (
    'with-toreversed',
    r'''(function(){ try { var a = new BigInt64Array([1n, 2n, 3n]); return a.with(1, 9n).join() + '|' + a.toReversed().join() + '|' + a.toSorted().join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,9,3|3,2,1|1,2,3',
  ),
  (
    'copywithin',
    r'''(function(){ try { return new BigInt64Array([1n,2n,3n,4n]).copyWithin(0, 2).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'3,4,3,4',
  ),
  (
    'buffer-share',
    r'''(function(){ try { var buf = new ArrayBuffer(16); var a = new BigInt64Array(buf); var b = new Uint8Array(buf); a[0] = 258n; return [b[0], b[1], b[2], b.length].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,1,0,16',
  ),
  (
    'offset',
    r'''(function(){ try { var buf = new ArrayBuffer(24); var a = new BigInt64Array(buf, 8, 2); a[1] = 4n; return a.length + ',' + new BigInt64Array(buf)[2]; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,4',
  ),
  (
    'bad-offset',
    r'''(function(){ try { return new BigInt64Array(new ArrayBuffer(16), 3); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'RangeError:start offset of BigInt64Array should be a multiple of 8',
  ),
  (
    'bad-length',
    r'''(function(){ try { return new BigInt64Array(new ArrayBuffer(12)); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'RangeError:byte length of BigInt64Array should be a multiple of 8',
  ),
  (
    'dataview-get',
    r'''(function(){ try { var dv = new DataView(new ArrayBuffer(16)); dv.setBigInt64(0, -2n); dv.setBigUint64(8, 2n**64n - 1n, true); return [dv.getBigInt64(0), dv.getBigUint64(0), dv.getBigUint64(8, true), dv.getBigInt64(8, true), dv.getUint8(7)].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'-2,18446744073709551614,18446744073709551615,-1,254',
  ),
  (
    'dataview-little',
    r'''(function(){ try { var dv = new DataView(new ArrayBuffer(8)); dv.setBigInt64(0, 1n, true); return [dv.getUint8(0), dv.getUint8(7), dv.getBigInt64(0, true), dv.getBigInt64(0)].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,0,1,72057594037927936',
  ),
  (
    'dataview-number-rejected',
    r'''(function(){ try { var dv = new DataView(new ArrayBuffer(8)); dv.setBigInt64(0, 1); return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert 1 to a BigInt',
  ),
  (
    'dataview-range',
    r'''(function(){ try { var dv = new DataView(new ArrayBuffer(4)); return dv.getBigInt64(0); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'RangeError:Offset is outside the bounds of the DataView',
  ),
  (
    'atomics',
    r'''(function(){ try { var a = new BigInt64Array(2); var r = [Atomics.add(a, 0, 5n), Atomics.load(a, 0), Atomics.sub(a, 0, 2n), Atomics.load(a, 0), Atomics.exchange(a, 1, 9n), Atomics.compareExchange(a, 1, 9n, 11n), Atomics.load(a, 1), Atomics.and(a, 1, 3n), Atomics.or(a, 1, 4n), Atomics.xor(a, 1, 1n), Atomics.store(a, 0, 100n), Atomics.load(a, 0)]; return r.join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'0,5,5,3,0,9,11,11,3,7,100,100',
  ),
  (
    'atomics-number-rejected',
    r'''(function(){ try { var a = new BigInt64Array(1); Atomics.add(a, 0, 1); return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot convert 1 to a BigInt',
  ),
  (
    'typeof-ctor',
    r'''(function(){ try { return [typeof BigInt64Array, BigInt64Array.name, BigInt64Array.length, Object.getPrototypeOf(BigInt64Array.prototype) === Object.getPrototypeOf(Int8Array.prototype)].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'function,BigInt64Array,3,true',
  ),
  (
    'tag',
    r'''(function(){ try { return [new BigInt64Array(1)[Symbol.toStringTag], new BigUint64Array(1)[Symbol.toStringTag]].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'BigInt64Array,BigUint64Array',
  ),
  (
    'ctor-no-new',
    r'''(function(){ try { return BigInt64Array(1); } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Constructor BigInt64Array requires 'new'",
  ),
  (
    'negative-zero-index',
    r'''(function(){ try { var a = new BigInt64Array([1n]); return [a[-1], a[1], a['0'], '0' in a, 1 in a].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r',,1,true,false',
  ),
  (
    'structured-clone',
    r'''(function(){ try { var a = new BigInt64Array([1n, -2n]); var b = structuredClone(a); b[0] = 5n; return [a.join(), b.join(), b instanceof BigInt64Array].join('|'); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,-2|5,-2|true',
  ),
  (
    'big-values-roundtrip',
    r'''(function(){ try { var a = new BigInt64Array(2); a[0] = 9223372036854775807n; a[1] = -9223372036854775808n; return a.join() + '|' + (a[0] + 1n) ; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'9223372036854775807,-9223372036854775808|9223372036854775808',
  ),
  (
    'unsigned-max',
    r'''(function(){ try { var a = new BigUint64Array(1); a[0] = 18446744073709551615n; return a[0] + '|' + (a[0] === 2n**64n - 1n); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'18446744073709551615|true',
  ),
  (
    'compare-sort-mixed-sign',
    r'''(function(){ try { return new BigUint64Array([2n**63n, 1n, 2n**64n - 1n]).sort().join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'1,9223372036854775808,18446744073709551615',
  ),
  (
    'length-prop',
    r'''(function(){ try { var a = new BigInt64Array(5); a.length = 2; return a.length; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'5',
  ),
  (
    'json',
    r'''(function(){ try { return JSON.stringify(Array.from(new BigInt64Array([1n])).map(String)); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'''["1"]''',
  ),
  (
    'array-methods-generic',
    r'''(function(){ try { return Array.prototype.map.call(new BigInt64Array([1n, 2n]), x => x * 2n).join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'2,4',
  ),
  (
    'instanceof',
    r'''(function(){ try { var a = new BigInt64Array(1); return [a instanceof BigInt64Array, ArrayBuffer.isView(a), a.buffer instanceof ArrayBuffer].join(); } catch (e) { return e.name + ':' + e.message; } })()''',
    r'true,true,true',
  ),
];

void main() {
  group('BigInt64Array and BigUint64Array', () {
    for (final (name, source, expected) in _cases) {
      test(name, () {
        final js = JsHarness()..vm.runScript('var result;');
        expect(js.run('result = $source').toString(), expected);
      });
    }

    test('console formatting writes elements as BigInts', () {
      final js = JsHarness();
      expect(
        js.show('result = new BigInt64Array([1n, -2n]);'),
        'BigInt64Array(2) [ 1n, -2n ]',
      );
    });

    test('typed array reads and writes by index stay fast', () {
      final js = JsHarness();
      const source = '''
        var a = new Float64Array(1000), b = new BigInt64Array(1000), u = new Uint8Array(1000);
        var s = 0;
        for (var round = 0; round < 300; round++) {
          for (var i = 0; i < 1000; i++) { a[i] = i * 0.5; u[i] = i; b[i] = 7n; s += a[i] + u[i]; }
        }
        result = s;
      ''';
      final watch = Stopwatch()..start();
      expect(js.run(source), greaterThan(0));
      expect(watch.elapsedMilliseconds, lessThan(5000));
    });
  });
}
