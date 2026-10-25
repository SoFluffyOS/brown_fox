import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  test('one site reads the right value from many kinds of object', () {
    expect(
      run('''
        class A { constructor() { this.x = 'a'; } who() { return 'A'; } }
        class B { constructor() { this.x = 'b'; } who() { return 'B'; } }
        var protos = [];
        for (var i = 0; i < 12; i++) protos.push({who: (function (n) { return function () { return 'p' + n; }; })(i)});
        var objects = [new A(), new B(), {x: null}, {y: 1, x: 'y'}, Object.create(null)];
        for (var i = 0; i < 12; i++) { var o = Object.create(protos[i]); o.x = i; objects.push(o); }
        function read(o) { return o.x + ':' + (typeof o.who === 'function' ? o.who() : '-'); }
        var out = [];
        for (var round = 0; round < 3; round++) {
          if (round === 2) { B.prototype.who = function () { return 'B2'; }; protos[3].who = function () { return 'q3'; }; }
          out.push(objects.map(read).join(' '));
        }
        result = out.join(' | ');'''),
      'a:A b:B null:- y:- undefined:- 0:p0 1:p1 2:p2 3:p3 4:p4 5:p5 6:p6 7:p7 '
      '8:p8 9:p9 10:p10 11:p11 | a:A b:B null:- y:- undefined:- 0:p0 1:p1 '
      '2:p2 3:p3 4:p4 5:p5 6:p6 7:p7 8:p8 9:p9 10:p10 11:p11 | a:A b:B2 '
      'null:- y:- undefined:- 0:p0 1:p1 2:p2 3:q3 4:p4 5:p5 6:p6 7:p7 8:p8 '
      '9:p9 10:p10 11:p11',
    );
  });

  test('one site writes and adds properties on many kinds of object', () {
    expect(
      run('''
        var shapes = [{}, {a: 1}, {b: 1}, {a: 1, b: 2}, [], function () {}];
        function set(o, v) { o.z = v; return o.z; }
        var out = [];
        for (var round = 0; round < 3; round++)
          for (var i = 0; i < shapes.length; i++) out.push(set(shapes[i], round * 10 + i));
        var frozen = Object.freeze({z: 'kept'});
        set(frozen, 1);
        var guarded = {}; Object.defineProperty(guarded, 'z', {set: function (v) { out.push('setter ' + v); }});
        set(guarded, 7);
        result = out.join() + ' ' + frozen.z;'''),
      '0,1,2,3,4,5,10,11,12,13,14,15,20,21,22,23,24,25,setter 7 kept',
    );
  });

  test('properties holding null are read from the cache', () {
    // Fibers, linked lists and trees end in null; such reads used to miss
    // the cache every time and look the key up again.
    String loop(String value) =>
        '(function () { var node = {a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, '
        'h: 8, i: 9, j: 10, value: 1, next: $value}, s = 0; '
        'for (var i = 0; i < 1000000; i++) { if (node.next === $value) '
        's += node.value; } result = s; })();';
    final nulls = best(loop('null'));
    final numbers = best(loop('0'));
    report('1M reads of a null property', nulls);
    expect(nulls, lessThan(numbers * 1.6));
  });

  test('a site seeing a few kinds of object stays quick', () {
    final ms = best('''
      function Fiber(tag) { this.tag = tag; this.child = null; this.sibling = null; this.memo = tag; }
      class Box { constructor(v) { this.tag = v; this.child = null; this.sibling = null; this.memo = v; } }
      var Leaf = function (v) { this.tag = v; this.child = null; this.sibling = null; this.memo = v; };
      Leaf.prototype = Object.create(Box.prototype);
      var items = [new Fiber(1), new Box(2), new Leaf(3), {tag: 4, child: null, sibling: null, memo: 4}];
      var s = 0;
      for (var i = 0; i < 400000; i++) {
        var f = items[i & 3];
        if (f.child === null && f.sibling === null) s += f.tag + f.memo;
      }
      result = s;''');
    report('400k reads over four kinds of object', ms * 1.0);
    expect(ms, lessThan(500));
  });
}
