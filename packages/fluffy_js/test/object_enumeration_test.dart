import 'package:fluffy_js/src/vm/values.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

/// Script that fills `big` with more keys than an object keeps in shape form.
const String _bigObject = '''
  var big = {};
  for (var i = 0; i < 300; i++) big['k' + i] = i;
''';

void main() {
  group('enumeration keys', () {
    test('a big object lists its keys in insertion order, indices first', () {
      expect(
        run('''
          $_bigObject
          big[7] = 'x'; big[2] = 'y';
          var keys = Object.keys(big);
          result = [keys.length, keys[0], keys[1], keys[2], keys[301]].join(',');
        '''),
        '302,2,7,k0,k299',
      );
    });

    test('a key added after a loop is listed by the next one', () {
      expect(
        run('''
          $_bigObject
          var first = 0;
          for (var key in big) first++;
          big.extra = 1;
          var second = 0, last;
          for (var key in big) { second++; last = key; }
          result = [first, second, last, Object.keys(big).length].join(',');
        '''),
        '300,301,extra,301',
      );
    });

    test('a key removed after a loop is left out of the next one', () {
      expect(
        run('''
          $_bigObject
          Object.keys(big);
          delete big.k5;
          var seen = [];
          for (var key in big) if (key === 'k5' || key === 'k6') seen.push(key);
          result = [seen.join('|'), Object.keys(big).length, 'k5' in big].join(',');
        '''),
        'k6,299,false',
      );
    });

    test('a key deleted during a loop is not visited', () {
      expect(
        run('''
          $_bigObject
          var visited = 0, sawLate = false;
          for (var key in big) {
            if (key === 'k0') delete big.k299;
            if (key === 'k299') sawLate = true;
            visited++;
          }
          result = [visited, sawLate].join(',');
        '''),
        '299,false',
      );
    });

    test('a key deleted during a loop over a small object is not visited', () {
      expect(
        run('''
          var small = {a: 1, b: 2, c: 3};
          var seen = [];
          for (var key in small) {
            if (key === 'a') delete small.c;
            seen.push(key);
          }
          result = seen.join(',');
        '''),
        'a,b',
      );
    });

    test('a key deleted from another object keeps the loop going', () {
      expect(
        run('''
          $_bigObject
          var other = {x: 1};
          var visited = 0;
          for (var key in big) {
            if (key === 'k0') delete other.x;
            visited++;
          }
          result = visited;
        '''),
        '300',
      );
    });

    test('the keys Object.keys returns are its own to change', () {
      expect(
        run('''
          var shaped = {a: 1, b: 2};
          var first = Object.keys(shaped);
          first.push('z'); first.sort().reverse();
          $_bigObject
          var keys = Object.keys(big);
          keys.length = 1;
          result = [Object.keys(shaped).join(''), Object.keys(big).length].join(',');
        '''),
        'ab,300',
      );
    });

    test('objects of one shape share one list of keys', () {
      final first = JsObject()
        ..put('a', 1)
        ..put('b', 2);
      final second = JsObject()
        ..put('a', 3)
        ..put('b', 4);
      expect(first.ownKeys(), ['a', 'b']);
      expect(identical(first.ownKeys(), second.ownKeys()), isTrue);
    });

    test('a hidden key hides only on the object that hides it', () {
      expect(
        run('''
          var first = {a: 1, b: 2};
          var second = {a: 1, b: 2};
          Object.defineProperty(second, 'a', {enumerable: false});
          result = [Object.keys(first).join(''), Object.keys(second).join('')].join(',');
        '''),
        'ab,b',
      );
    });
  });
}
