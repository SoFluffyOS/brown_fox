import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('method reads on strings', () {
    test('a site follows changes to String.prototype', () {
      expect(
        run('''
          var out = [];
          function first(s) { return s.charAt(0); }
          for (var i = 0; i < 3; i++) out.push(first('abc'));
          String.prototype.charAt = function () { return 'patched'; };
          out.push(first('abc'));
          delete String.prototype.charAt;
          try { first('abc'); } catch (e) { out.push(e.name); }
          String.prototype.shout = function () { return this.toUpperCase() + '!'; };
          function shout(s) { return s.shout(); }
          out.push(shout('hi'), shout('yo'));
          Object.defineProperty(String.prototype, 'twice', { get: function () { return this + this; }, configurable: true });
          function twice(s) { return s.twice; }
          out.push(twice('ab'), twice('c'));
          result = out.join();'''),
        'a,a,a,patched,TypeError,HI!,YO!,abab,cc',
      );
    });

    test('a site that sees strings and objects reads each correctly', () {
      expect(
        run('''
          var things = ['xy', {slice: function () { return 'own'; }}, 'pq', new String('rs'), 'mn'];
          var out = [];
          for (var round = 0; round < 2; round++)
            for (var i = 0; i < things.length; i++) out.push(things[i].slice(1));
          function has(s) { return s.hasOwnProperty('0') + ':' + s.length + ':' + s[1]; }
          out.push(has('ab'), has('ab'));
          Object.prototype.extra = function () { return 'inherited ' + typeof this; };
          function extra(s) { return s.extra(); }
          out.push(extra('a'), extra('b'));
          result = out.join('|');'''),
        'y|own|q|s|n|y|own|q|s|n|true:2:b|true:2:b|inherited object|inherited object',
      );
    });

    test('a strict method sees the string itself as this', () {
      expect(
        run('''
          String.prototype.kind = function () { 'use strict'; return typeof this; };
          String.prototype.loose = function () { return typeof this; };
          var out = [];
          for (var i = 0; i < 2; i++) out.push('a'.kind(), 'a'.loose());
          result = out.join();'''),
        'string,object,string,object',
      );
    });

    test('speed calling string methods in a loop', () {
      final ms = speed.best('''
        var t = 'the quick brown fox jumps over the lazy dog', s = 0;
        for (var k = 0; k < 20000; k++)
          for (var i = 0; i < t.length; i++) s += t.charCodeAt(i);
        result = s;''');
      speed.report('860k charCodeAt calls', ms);
      expect(ms, lessThan(400));
    });
  });
}
