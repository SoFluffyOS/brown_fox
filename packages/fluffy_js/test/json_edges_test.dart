import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('JSON.stringify', () {
    test('skips what has no JSON form and nulls it in arrays', () {
      expect(
        run(
          '''
          const o = {a: undefined, b: () => 1, c: Symbol('s'), d: [undefined, () => 1, Symbol('x'), NaN, -0, 1e21, Infinity], e: new Date(0), f: null, g: new Map([[1, 2]]), h: new Set([1])};
          result = JSON.stringify(o) + '|' + JSON.stringify(undefined) + '|' + JSON.stringify(() => 1) + '|' + JSON.stringify('x');''',
        ),
        '{"d":[null,null,null,null,0,1e+21,null],"e":"1970-01-01T00:00:00.000Z","f":null,"g":{},"h":{}}|undefined|undefined|"x"',
      );
    });

    test('indents, escapes and keeps empty containers short', () {
      expect(
        run(
          '''
          const text = JSON.stringify({a: [], b: {}, c: [1, {d: 'q"\\\\\\n\\u0001'}], e: 'é\\ud800'}, null, 2);
          result = text + '|' + JSON.stringify([1, [2]], null, '--') + '|' + JSON.stringify({a: 1}, null, 20).length;''',
        ),
        '{\n  "a": [],\n  "b": {},\n  "c": [\n    1,\n    {\n      "d": "q\\"\\\\\\n\\u0001"\n    }\n  ],\n  "e": "é\\ud800"\n}|[\n--1,\n--[\n----2\n--]\n]|20',
      );
    });

    test('call toJSON and replacers with keys and the holder', () {
      expect(
        run(
          '''
          const seen = [];
          const text = JSON.stringify({a: 1, b: {toJSON(k) { return 'key:' + k; }}, c: [10, 20]}, function (k, v) {
            seen.push(typeof k + ':' + k + ':' + (this === undefined ? 'u' : Array.isArray(this) ? 'arr' : 'obj'));
            return typeof v === 'number' ? v + 1 : v;
          });
          result = text + '|' + seen.join();
          result += '|' + JSON.stringify({a: 1, b: 2, c: {a: 3, d: 4}}, ['a', 'c']);''',
        ),
        '{"a":2,"b":"key:b","c":[11,21]}|string::obj,string:a:obj,string:b:obj,string:c:obj,string:0:arr,string:1:arr|{"a":1,"c":{"a":3}}',
      );
    });

    test('reject cycles and BigInt but accept shared references', () {
      expect(
        run('''
          const shared = {x: 1}, out = [];
          out.push(JSON.stringify({a: shared, b: shared, c: [shared, shared]}));
          const loop = {}; loop.self = [loop];
          try { JSON.stringify(loop); } catch (e) { out.push(e.constructor.name); }
          try { JSON.stringify({n: 1n}); } catch (e) { out.push(e.constructor.name); }
          result = out.join('|');'''),
        '{"a":{"x":1},"b":{"x":1},"c":[{"x":1},{"x":1}]}|TypeError|TypeError',
      );
    });
  });

  group('JSON.parse', () {
    test('reads numbers like the grammar says', () {
      expect(
        run('''
          const out = ['0', '-0', '12', '-7', '1.5', '-0.25', '1e3', '1E+2', '2e-2', '123456789012345678', '0.1e1', '9007199254740993']
            .map(t => { const v = JSON.parse(t); return Object.is(v, -0) ? '-0' : String(v); });
          result = out.join();'''),
        '0,-0,12,-7,1.5,-0.25,1000,100,0.02,123456789012345680,1,9007199254740992',
      );
    });

    test('reads strings with and without escapes', () {
      expect(
        run(
          '''
          result = [JSON.parse('"plain"'), JSON.parse('"a\\\\nb"'), JSON.parse('"\\\\u00e9\\\\u0041"'), JSON.parse('"x\\\\"y\\\\\\\\"'),
            JSON.parse('{"k\\\\u0031":"v"}').k1, JSON.parse('""').length].join('|');''',
        ),
        'plain|a\nb|éA|x"y\\|v|0',
      );
    });

    test('reports where the text goes wrong', () {
      expect(
        run('''
          const out = [];
          for (const t of ['', '[1,]', '01', '-', '1.', '{"a":1', '"abc', '"a\\nb"', '[1 2]', 'nul', '{"a" 1}', '1e', '"\\\\x"']) {
            try { JSON.parse(t.replace('\\\\n', String.fromCharCode(10))); out.push('ok'); } catch (e) { out.push(e.message); }
          }
          result = out.join('|');'''),
        "Unexpected end of JSON input|Unexpected token ']' at position 3|Unexpected token '1' at position 1|Unexpected token '-' at position 0|Unexpected token '.' at position 1|Unexpected end of JSON input|Unexpected end of JSON input|Unexpected token '\n' at position 2|Unexpected token '2' at position 3|Unexpected token 'n' at position 0|Unexpected token '1' at position 5|Unexpected token 'e' at position 1|Unexpected token 'x' at position 2",
      );
    });

    test('builds objects whose keys behave like ordinary ones', () {
      expect(
        run(
          '''
          const o = JSON.parse('{"b":1,"a":2,"2":3,"1":4,"__proto__":5,"a":6}');
          result = [Object.keys(o).join(), o.a, JSON.stringify(o), Object.getPrototypeOf(o) === Object.prototype].join('|');''',
        ),
        '1,2,b,a,__proto__|6|{"1":4,"2":3,"b":1,"a":6,"__proto__":5}|true',
      );
    });

    test('round trips a large document quickly', () {
      final ms = speed.best('''
        var big = [];
        for (var i = 0; i < 12000; i++) big.push({id: i, name: 'item' + i, tags: ['a', 'b'], nested: {v: i * 1.5, ok: true}});
        var text = JSON.stringify(big), back = JSON.parse(text);
        result = text.length + back.length + JSON.stringify(back).length;''');
      speed.report('stringify, parse and stringify of 1 MB', ms);
      expect(ms, lessThan(1500));
    });
  });
}
