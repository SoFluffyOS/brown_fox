import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('regular expression literals', () {
    test('make a new object per evaluation with its own lastIndex', () {
      expect(
        run('''
          const made = [];
          for (let i = 0; i < 3; i++) made.push(/a/g);
          made[0].exec('aaa'); made[0].exec('aaa');
          result = [made[0] === made[1], made[0].lastIndex, made[1].lastIndex, made[2].source, made[2].flags,
            Object.keys(made[0]).length].join();'''),
        'false,2,0,a,g,0',
      );
    });

    test('keep syntax errors and flags per pattern', () {
      expect(
        run('''
          const out = [];
          for (const flags of ['', 'i', 'gi', 'gi']) out.push(new RegExp('Ab', flags).test('ab'));
          for (let i = 0; i < 2; i++) { try { new RegExp('(', ''); } catch (e) { out.push(e.constructor.name); } }
          result = out.join();'''),
        'false,true,true,true,SyntaxError,SyntaxError',
      );
    });

    test('keep replace results for first-only, global and expanded forms', () {
      expect(
        run('''
          const t = 'one two one';
          result = [t.replace(/one/, '1'), t.replace(/one/g, '1'), t.replace(/(t)(w)o/, '[\$2\$1\$&]'),
            t.replace(/x/, 'y'), t.replace(/o(n)e/, (m, g, i) => m + g + i), 'a-b'.replace(/(?<l>a)/, '<\$<l>>'),
            t.replace(/one/, () => '\$&')].join('|');'''),
        '1 two one|1 two 1|one [wttwo] one|one two one|onen0 two one|<a>-b|\$& two one',
      );
    });

    test('map case for ASCII, other scripts and Turkish locales', () {
      expect(
        run(
          '''
          result = ['Hello, World 42'.toUpperCase(), 'Hello, World 42'.toLowerCase(), 'straße'.toUpperCase(),
            'ÀÉ'.toLowerCase(), 'ΑΣ'.toLowerCase(), 'iI'.toLocaleUpperCase('tr'), 'iI'.toLocaleLowerCase('tr')].join('|');''',
        ),
        'HELLO, WORLD 42|hello, world 42|STRASSE|àé|ας|İI|iı',
      );
    });

    test('a literal in a loop and case mapping stay quick', () {
      final ms = speed.best('''
        var s = 0, text = 'the quick brown fox';
        for (var i = 0; i < 100000; i++) { if (/fox/.test(text)) s++; s += text.toUpperCase().length + text.replace(/o/, '0').length; }
        result = s;''');
      speed.report('100k literals, upper-casings and replaces', ms);
      expect(ms, lessThan(2000));
    });
  });
}
