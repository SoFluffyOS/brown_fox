import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  test(
    'parsed keys stay right when they share or collide in the key table',
    () {
      expect(
        run(
          r'''
        var keys = [];
        for (var i = 0; i < 300; i++) keys.push('k' + i, 'k' + i + 'x', 'K' + i);
        var text = '[' + [0, 1].map(function () {
          return '{' + keys.map(function (k, i) { return JSON.stringify(k) + ':' + i; }).join(',') + '}';
        }).join(',') + ']';
        var parsed = JSON.parse(text), bad = 0;
        for (var r = 0; r < 2; r++)
          for (var i = 0; i < keys.length; i++) if (parsed[r][keys[i]] !== i) bad++;
        var odd = JSON.parse('{"a\\"b":1,"a":2,"":3,"ab":4,"a\\u0062":5,"é":6,"😀":7}');
        result = [bad, Object.keys(parsed[1]).length, JSON.stringify(odd), Object.keys(odd).join('|')].join(' ');''',
        ),
        '0 900 {"a\\"b":1,"a":2,"":3,"ab":5,"é":6,"😀":7} a"b|a||ab|é|😀',
      );
    },
  );

  test('written text keeps every kind of character and grows as needed', () {
    expect(
      run(r'''
        var long = '';
        for (var i = 0; i < 2000; i++) long += String.fromCharCode(32 + i % 3000);
        var value = {t: true, f: false, n: null, s: 'é€😀\ud800x\n"\\', long: long, list: [1.5, -0, 1e21, NaN]};
        var text = JSON.stringify(value);
        var back = JSON.parse(text);
        result = [text.length, back.long === long, back.s === value.s, JSON.stringify(back.list),
          text.slice(0, 40), JSON.stringify([true, false])].join(' ');'''),
      '2091 true true [1.5,0,1e+21,null] {"t":true,"f":false,"n":null,"s":"é€😀\\u [true,false]',
    );
  });
}
