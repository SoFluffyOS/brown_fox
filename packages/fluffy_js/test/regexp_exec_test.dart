import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('RegExp exec from lastIndex', () {
    test('anchors and lookbehind see the text before lastIndex', () {
      expect(
        run('''
          const out = [];
          const start = /^a/g; start.lastIndex = 1; out.push(start.exec('aaa'));
          const word = /\\bb/g; word.lastIndex = 1; out.push(word.exec('ab b') && word.lastIndex);
          const behind = /(?<=a)b/g; behind.lastIndex = 1; const m = behind.exec('abab'); out.push(m.index);
          const line = /^b/gm; line.lastIndex = 1; out.push(line.exec('a\\nb').index);
          result = out.join('|');'''),
        '|4|1|2',
      );
    });

    test('global loops report indexes, groups and empty matches', () {
      expect(
        run('''
          const out = [];
          const re = /(\\d+)-(\\w*)/g; let m;
          while ((m = re.exec('x 12-ab 7- 300-zz')) !== null) out.push(m.index + ':' + m[1] + ':' + m[2] + ':' + re.lastIndex);
          const empty = /a*/g, hits = [];
          while ((m = empty.exec('baac')) !== null) { hits.push(m.index + m[0]); if (empty.lastIndex > 4) break; }
          const sticky = /a/y; sticky.lastIndex = 1;
          out.push(String(sticky.exec('ba')), sticky.lastIndex, String(sticky.exec('ba')), sticky.lastIndex);
          result = out.join(',') + '|' + hits.join();'''),
        '2:12:ab:7,8:7::10,11:300:zz:17,a,2,null,0|0,1aa,3,4',
      );
    });

    test('long loops stay linear in the text length', () {
      final ms = speed.best('''
        var re = /(\\d+)-(\\w+)/g, text = 'abc 123-foo def 456-bar '.repeat(8000), s = 0, m;
        while ((m = re.exec(text)) !== null) { s += m[1].length; }
        result = s;''');
      speed.report('16000 exec steps over 190 KB', ms);
      expect(ms, lessThan(1500));
    });
  });

  test('match results, replacements and splits carry every group', () {
    expect(
      run(r"""
        var re = /(a)(b)?(c)/g, text = 'abc ac abc';
        var m = re.exec(text);
        var out = [m.length, m.join('-'), m.index, m.input === text, m.groups];
        out.push('ac'.match(/(a)(b)?(c)/).join('-'));
        out.push(text.replace(re, function (all, a, b, c, at) { return '[' + [a, b, c, at].join(',') + ']'; }));
        out.push(text.replace(re, '$3$2$1'));
        out.push('x1y2z'.split(/(\d)/).join('|'));
        var named = /(?<y>\d{4})-(?<m>\d\d)/.exec('on 2024-05');
        out.push(named.groups.y + named.groups.m, named.length);
        result = out.join(' ');"""),
      '4 abc-a-b-c 0 true  ac-a--c [a,b,c,0] [a,,c,4] [a,b,c,7] cba ca cba '
      'x|1|y|2|z 202405 3',
    );
  });
}
