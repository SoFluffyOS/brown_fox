import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  test('a sloppy function sees a primitive receiver as its wrapper', () {
    expect(
      run('''
        String.prototype.loose = function () { return typeof this + ':' + (this instanceof String) + ':' + this.toUpperCase() + ':' + (this + this); };
        Number.prototype.loose = function () { return typeof this + ':' + (this + 1); };
        Boolean.prototype.loose = function () { return typeof this + ':' + this.valueOf(); };
        function strictKind() { 'use strict'; return typeof this; }
        function looseKind() { return typeof this; }
        var out = ['ab'.loose(), (5).loose(), true.loose()];
        for (var i = 0; i < 2; i++) {
          out.push(looseKind.call('x'), strictKind.call('x'), looseKind.call(1), strictKind.call(Symbol()));
        }
        out.push(['a'].map(function () { return typeof this; }, 'ctx')[0]);
        out.push(looseKind.call(undefined), looseKind.call(null) === 'object');
        result = out.join('|');'''),
      'object:true:AB:abab|object:6|object:true|object|string|object|symbol|object|string|object|symbol|object|object|true',
    );
  });
}
