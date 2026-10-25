import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart';

void main() {
  test('call and apply of built-ins give what Chrome gives', () {
    expect(
      JsHarness().run('''
        var out = [];
        var has = Object.prototype.hasOwnProperty, str = Object.prototype.toString, slice = Array.prototype.slice;
        var o = {a: 1};
        out.push(has.call(o, 'a'), has.call(o, 'b'), str.call([]), str.call(null), str.call());
        (function () { out.push(slice.call(arguments).join('-'), slice.call(arguments, 1).join('-'), slice.call(arguments, 1, 2).join('-')); })(1, 2, 3);
        var arr = [1]; Array.prototype.push.apply(arr, [2, 3]); arr.push.apply(arr, arr); out.push(arr.join());
        out.push(Math.max.apply(null, [3, 9, 2]), Math.max.apply(null), Math.max.apply(Math, {length: 2, 0: 5, 1: 7}));
        out.push(String.fromCharCode.apply(null, [104, 105]), String.prototype.toUpperCase.call('abc'), String.prototype.slice.call('hello', 1, 3));
        out.push([].concat.call([1], [2], 3).join(), Array.prototype.map.call('ab', function (c) { return c + c; }).join());
        out.push(Function.prototype.call.call(str, [1]), Reflect.apply(has, o, ['a']), Object.keys.call(null, {x: 1}).join());
        var p = new Proxy(function () { return 'px'; }, {}); out.push(p.call(null), Function.prototype.apply.call(p, null, []));
        result = out.join(' ');'''),
      'true false [object Array] [object Null] [object Undefined] 1-2-3 2-3 2 '
      '1,2,3,1,2,3 9 -Infinity 7 hi ABC el 1,2,3 aa,bb [object Array] true x '
      'px px',
    );
  });

  test('hasOwnProperty.call in a loop stays quick', () {
    final ms = best('''
      var has = Object.prototype.hasOwnProperty, o = {a: 1, b: 2}, n = 0;
      for (var i = 0; i < 300000; i++) { if (has.call(o, 'a')) n++; }
      result = n;''');
    report('300k hasOwnProperty.call', ms);
    expect(ms, lessThan(250));
  });
}
