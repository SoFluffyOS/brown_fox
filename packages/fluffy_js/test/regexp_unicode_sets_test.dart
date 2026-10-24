import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Each program is a function expression returning a string, with what V8
/// gives for it.
const List<(String, String, String)> _cases = [
  (
    'flag-prop',
    r'''(function(){ try { var r = /a/v; return [r.unicodeSets, r.unicode, r.flags, r.source, String(r)].join(); } catch (e) { return e.name; } })()''',
    r'true,false,v,a,/a/v',
  ),
  (
    'flag-uv-conflict',
    r'''(function(){ try { return new RegExp('a', 'uv'); } catch (e) { return e.name; } })()''',
    r'SyntaxError',
  ),
  (
    'flag-order',
    r'''(function(){ try { return /a/gimsvy.flags + '|' + /a/dv.flags; } catch (e) { return e.name; } })()''',
    r'gimsvy|dv',
  ),
  (
    'diff-letters',
    r'''(function(){ try { var r = /^[\p{L}--[a-z]]$/v; return ['a','b','A','é','1','Z'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,false,true,true,false,true',
  ),
  (
    'diff-shorthand',
    r'''(function(){ try { var r = /^[\w--\d]$/v; return ['a','_','7','Z'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,false,true',
  ),
  (
    'intersect',
    r'''(function(){ try { var r = /^[[a-z]&&[aeiou]]$/v; return ['a','b','e','z','A'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,false,true,false,false',
  ),
  (
    'intersect-prop',
    r'''(function(){ try { var r = /^[\p{L}&&\p{ASCII}]$/v; return ['a','é','Z','1'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,false,true,false',
  ),
  (
    'union-nested',
    r'''(function(){ try { var r = /^[[a-c][x-z]]$/v; return ['a','c','d','x','z','m'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,false,true,true,false',
  ),
  (
    'union-mixed',
    r'''(function(){ try { var r = /^[a-c\d[x-z]]$/v; return ['a','5','y','m'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,true,false',
  ),
  (
    'negated-diff',
    r'''(function(){ try { var r = /^[^[a-z]--[aeiou]]$/v; return ['a','b','1','E'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,false,true,true',
  ),
  (
    'negated-simple',
    r'''(function(){ try { var r = /^[^a-c]$/v; return ['a','d','1'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,true,true',
  ),
  (
    'negated-nested',
    r'''(function(){ try { var r = /^[^[a-c]]$/v; return ['a','d'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,true',
  ),
  (
    'chain-diff',
    r'''(function(){ try { var r = /^[[a-z]--[aeiou]--[xyz]]$/v; return ['b','x','a','m'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,false,false,true',
  ),
  (
    'chain-intersect',
    r'''(function(){ try { var r = /^[[a-z]&&[a-m]&&[h-z]]$/v; return ['g','h','m','n'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,true,true,false',
  ),
  (
    'string-alt',
    r'''(function(){ try { var r = /^[\q{abc|d}]$/v; return ['abc','d','ab','a'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,false,false',
  ),
  (
    'string-prefer-longest',
    r'''(function(){ try { var m = /[\q{a|ab|abc}]/v.exec('abcd'); return m[0]; } catch (e) { return e.name; } })()''',
    r'abc',
  ),
  (
    'string-with-chars',
    r'''(function(){ try { var r = /^[\q{xyz|k}a-c]$/v; return ['xyz','k','b','x'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,true,false',
  ),
  (
    'string-diff',
    r'''(function(){ try { var r = /^[[\q{ab|cd}a]--\q{ab}]$/v; return ['ab','cd','a'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,true,true',
  ),
  (
    'string-intersect',
    r'''(function(){ try { var r = /^[\q{ab|cd}&&\q{cd|ef}]$/v; return ['ab','cd','ef'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,true,false',
  ),
  (
    'empty-string-alt',
    r'''(function(){ try { var m = /^x[\q{y|}]$/v; return [m.test('xy'), m.test('x')].join(); } catch (e) { return e.name; } })()''',
    r'true,true',
  ),
  (
    'escapes-in-class',
    r'''(function(){ try { var r = /^[\u0041-\u0043\x44\u{45}]$/v; return ['A','C','D','E','F'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,true,true,false',
  ),
  (
    'astral',
    r'''(function(){ try { var r = /^[[\u{1F600}-\u{1F64F}]--\u{1F610}]$/v; return ['\u{1F600}','\u{1F610}','\u{1F64F}','a'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,false,true,false',
  ),
  (
    'astral-literal',
    r'''(function(){ try { var r = /^[😀😁]$/v; return ['😀','😁','😂'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,false',
  ),
  (
    'global-replace',
    r'''(function(){ try { return 'a1b2c3'.replace(/[\d--[2]]/gv, '#'); } catch (e) { return e.name; } })()''',
    r'a#b2c#',
  ),
  (
    'match-all',
    r'''(function(){ try { return [...'a1b2c3'.matchAll(/[[a-z]--[b]]/gv)].map(m => m[0]).join(); } catch (e) { return e.name; } })()''',
    r'a,c',
  ),
  (
    'split',
    r'''(function(){ try { return 'a1b22c333d'.split(/[\d--[3]]+/v).join('|'); } catch (e) { return e.name; } })()''',
    r'a|b|c333d',
  ),
  (
    'lookahead-outside',
    r'''(function(){ try { return /(?=[\w--\d])\w+/v.exec('12abc3')[0]; } catch (e) { return e.name; } })()''',
    r'abc3',
  ),
  (
    'not-class-chars',
    r'''(function(){ try { var r = /^[a-c]+$/v; return [r.test('abc'), r.test('abd')].join(); } catch (e) { return e.name; } })()''',
    r'true,false',
  ),
  (
    'dash-literal',
    r'''(function(){ try { var r = /^[a\-z]$/v; return ['a','-','z','b'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,true,false',
  ),
  (
    'caret-escape',
    r'''(function(){ try { var r = /^[\^a]$/v; return ['^','a','b'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,false',
  ),
  (
    'syntax-escape-chars',
    r'''(function(){ try { var r = /^[\(\)\[\]\{\}\/\-\|]+$/v; return r.test('()[]{}/-|'); } catch (e) { return e.name; } })()''',
    r'true',
  ),
  (
    'class-in-group',
    r'''(function(){ try { var m = /(?<w>[\p{L}--[aeiou]]+)\d/v.exec('xyz12'); return m.groups.w; } catch (e) { return e.name; } })()''',
    r'xyz',
  ),
  (
    'case-insensitive',
    r'''(function(){ try { var r = /^[[a-c]--b]$/iv; return ['a','A','b','B','c'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,true,false,false,true',
  ),
  (
    'property-script',
    r'''(function(){ try { return /^[\p{Script=Greek}--[α]]+$/v.test('βγ') + ',' + /^[\p{Script=Greek}--[α]]+$/v.test('βα'); } catch (e) { return e.name; } })()''',
    r'true,false',
  ),
  (
    'digits-minus-seven',
    r'''(function(){ try { return '0123456789'.replace(/[\d--[7]]/gv, '').length; } catch (e) { return e.name; } })()''',
    r'1',
  ),
  (
    'without-v-literal',
    r'''(function(){ try { var r = new RegExp('^[a--b]+$', 'u'); return 'no'; } catch (e) { return e.name; } })()''',
    r'SyntaxError',
  ),
  (
    'exec-lastindex',
    r'''(function(){ try { var r = /[[a-z]--[b]]/gv; var o = []; var m; while ((m = r.exec('abcb')) !== null) o.push(m[0] + r.lastIndex); return o.join(); } catch (e) { return e.name; } })()''',
    r'a1,c3',
  ),
  (
    'sticky',
    r'''(function(){ try { var r = /[\d--[5]]/yv; r.lastIndex = 1; return r.test('a7') + ',' + r.lastIndex; } catch (e) { return e.name; } })()''',
    r'true,2',
  ),
  (
    'regexp-ctor',
    r'''(function(){ try { var r = new RegExp('[\\p{L}--[a-z]]', 'v'); return [r.test('a'), r.test('Q')].join() + '|' + r.source; } catch (e) { return e.name; } })()''',
    r'false,true|[\p{L}--[a-z]]',
  ),
  (
    'regexp-ctor-from-regexp',
    r'''(function(){ try { var r = new RegExp(/[[a-z]--[aeiou]]/v); return [r.flags, r.test('b'), r.test('a')].join(); } catch (e) { return e.name; } })()''',
    r'v,true,false',
  ),
  (
    'regexp-ctor-flags-override',
    r'''(function(){ try { var r = new RegExp(/[a-z]/v, 'u'); return r.flags; } catch (e) { return e.name; } })()''',
    r'u',
  ),
  (
    'inverse-prop-escape',
    r'''(function(){ try { var r = /^[\P{L}--\d]$/v; return ['a','1','-'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'false,false,true',
  ),
  (
    'word-boundary-in-class',
    r'''(function(){ try { var r = /^[\b]$/v; return [r.test('\b'), r.test('b')].join(); } catch (e) { return e.name; } })()''',
    r'true,false',
  ),
  (
    'nested-negated-inside',
    r'''(function(){ try { var r = /^[[a-z]--[^aeiou]]$/v; return ['a','b','e','z'].map(c => r.test(c)).join(); } catch (e) { return e.name; } })()''',
    r'true,false,true,false',
  ),
];

void main() {
  group('RegExp v flag', () {
    for (final (name, source, expected) in _cases) {
      test(name, () {
        final js = JsHarness()..vm.runScript('var result;');
        expect(js.run('result = $source').toString(), expected);
      });
    }

    test('an invalid class reports a SyntaxError', () {
      final js = JsHarness()..vm.runScript('var result;');
      expect(
        js.run(
          "result = (function(){ try { new RegExp('[a-z--b]', 'v'); return 'no'; } "
          'catch (e) { return e.name; } })()',
        ),
        'SyntaxError',
      );
    });
  });
}
