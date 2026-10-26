import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('natives called with one or two arguments', () {
    test('behave the same with fewer, equal and more arguments', () {
      expect(
        run('''
          const out = [];
          out.push('abc'.charAt(), 'abc'.charAt(1), 'abc'.charAt(2, 9, 9));
          out.push('abcabc'.indexOf('c'), 'abcabc'.indexOf('c', 3), 'abcabc'.indexOf());
          out.push('hello'.slice(1), 'hello'.slice(1, 3), 'hello'.slice(-2, 5, 5));
          const m = new Map(); m.set('a'); m.set('b', 2); m.set('c', 3, 4);
          out.push(m.get('a'), m.get('b'), m.get('c'), m.has('a'), m.get());
          result = out.join('|');'''),
        'a|b|c|2|5|-1|ello|el|lo||2|3|true|',
      );
    });

    test('String, Number and Object convert one argument without a list', () {
      final js = JsHarness();
      for (final name in ['String', 'Number', 'Object']) {
        final constructor = js.vm.globalObject.lookup(name);
        expect(constructor, isA<NativeFunction>());
        expect((constructor as NativeFunction).call1, isNotNull, reason: name);
      }
      expect(
        js.run('''
          const out = [String(1.5), String(Symbol('s')), String(null), String(), String('a', 'b')];
          out.push(Number('12'), Number(''), Number(), Number(10n), Number('x'));
          const o = {};
          out.push(Object(o) === o, typeof Object(1), Object(null).constructor === Object, typeof Object());
          result = out.join('|');'''),
        '1.5|Symbol(s)|null||a|12|0|0|10|NaN|true|object|true|object',
      );
    });

    test('push takes one or several values and sees array-likes', () {
      expect(
        run('''
          const a = [], out = [];
          out.push(a.push(1), a.push(2, 3), a.push(), a.push(undefined));
          const like = {length: 1, 0: 'x'};
          out.push(Array.prototype.push.call(like, 'y'), like.length, like[1]);
          result = out.join() + '|' + a.length;'''),
        '1,3,3,4,2,2,y|4',
      );
    });

    test('Math.max and Math.min keep their edge cases', () {
      expect(
        run('''
          const out = [];
          out.push(Math.max(1, 2), Math.max(2, 1), Math.min(1, 2), Math.min(2, 1));
          out.push(Math.max(1.5, 2), Math.min(1.5, 2), Math.max(NaN, 1), Math.min(1, NaN));
          out.push(Object.is(Math.max(0, -0), 0), Object.is(Math.max(-0, 0), 0));
          out.push(Object.is(Math.min(0, -0), -0), Object.is(Math.min(-0, 0), -0));
          out.push(Math.max('3', 2), Math.min(null, 5), Math.max(7), Math.max(), Math.max(1, 5, 3));
          result = out.join('|');'''),
        '2|2|1|1|2|1.5|NaN|NaN|true|true|true|true|3|0|7|-Infinity|5',
      );
    });

    test('arities and names are unchanged', () {
      expect(
        run(
          '''
          result = [Math.floor.length, Math.max.length, 'x'.charAt.length,
            Map.prototype.set.length, Map.prototype.get.name, [].push.length].join();''',
        ),
        '1,2,1,2,get,1',
      );
    });

    test('exceptions thrown by fast natives are caught', () {
      expect(
        run('''
          let caught = '';
          try { Map.prototype.get.call({}, 1); } catch (e) { caught = e.constructor.name; }
          try { 'x'.padStart(Symbol()); } catch (e) { caught += e.constructor.name; }
          result = caught;'''),
        'TypeErrorTypeError',
      );
    });

    test('math loops stay quick', () {
      final ms = speed.best('''
        var s = 0;
        for (var i = 1; i < 300000; i++) { s += Math.sqrt(i) + Math.floor(i / 3) + Math.max(i, 5) + Math.abs(-i) % 7; }
        result = s;''');
      speed.report('300k iterations of four Math calls', ms);
      expect(ms, lessThan(1500));
    });
  });
}
