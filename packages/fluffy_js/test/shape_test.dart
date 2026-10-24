import 'package:fluffy_js/src/vm/values.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('Shape', () {
    test('objects built the same way share a shape', () {
      final first = JsObject()
        ..put('a', 1)
        ..put('b', 2);
      final second = JsObject()
        ..put('a', 5)
        ..put('b', 6);
      final other = JsObject()
        ..put('b', 1)
        ..put('a', 2);
      expect(identical(first.propShape, second.propShape), isTrue);
      expect(identical(first.propShape, other.propShape), isFalse);
      expect(first.propShape.indexOf('b'), 1);
      expect(other.propShape.indexOf('b'), 0);
      expect(first.propShape.indexOf('c'), -1);
    });

    test('a branch off an earlier shape keeps both layouts intact', () {
      final base = JsObject()..put('a', 1);
      final left = JsObject()
        ..put('a', 1)
        ..put('x', 2)
        ..put('y', 3);
      final right = JsObject()
        ..put('a', 1)
        ..put('p', 2)
        ..put('q', 3)
        ..put('r', 4);
      expect(left.ownKeys(), ['a', 'x', 'y']);
      expect(right.ownKeys(), ['a', 'p', 'q', 'r']);
      expect(base.ownKeys(), ['a']);
      expect(left.propShape.indexOf('p'), -1);
      expect(right.propShape.indexOf('x'), -1);
      expect(right.rawGet('q'), 3);
    });

    test('long chains use the index and stay exact', () {
      final object = JsObject();
      for (var index = 0; index < 30; index++) {
        object.put('k$index', index);
      }
      final shorter = JsObject();
      for (var index = 0; index < 12; index++) {
        shorter.put('k$index', index * 2);
      }
      expect(object.rawGet('k29'), 29);
      expect(shorter.rawGet('k11'), 22);
      expect(shorter.propShape.indexOf('k20'), -1);
      expect(object.propShape.isDictionary, isFalse);
    });

    test('too many properties turn into a hash map and keep their order', () {
      final object = JsObject();
      for (var index = 0; index < 200; index++) {
        object.put('p$index', index);
      }
      expect(object.propShape.isDictionary, isTrue);
      expect(object.ownKeys().first, 'p0');
      expect(object.ownKeys().last, 'p199');
      expect(object.rawGet('p157'), 157);
      expect(object.hasOwn('p200'), isFalse);
    });

    test('computed keys cannot create unlimited layouts', () {
      final root = Shape.detachedRoot(ShapeKind.plain);
      final shapes = <Shape>{};
      var dictionaries = 0;
      for (var index = 0; index < 200; index++) {
        final object = JsObject(null, root)..putComputed('user$index', index);
        shapes.add(object.propShape);
        if (object.propShape.isDictionary) dictionaries++;
        expect(object.rawGet('user$index'), index);
      }
      expect(dictionaries, greaterThan(100));
      expect(shapes.length, lessThan(100));
    });

    test('the same computed keys in the same order share layouts', () {
      final root = Shape.detachedRoot(ShapeKind.plain);
      final first = JsObject(null, root)
        ..putComputed('computedA', 1)
        ..putComputed('computedB', 2);
      final second = JsObject(null, root)
        ..putComputed('computedA', 3)
        ..putComputed('computedB', 4);
      expect(identical(first.propShape, second.propShape), isTrue);
      expect(first.propShape.isDictionary, isFalse);
    });

    test('deleting the newest property keeps the shape, others do not', () {
      final object = JsObject()
        ..put('a', 1)
        ..put('b', 2)
        ..put('c', 3);
      final twin = JsObject()
        ..put('a', 1)
        ..put('b', 2);
      object.delete('c');
      expect(identical(object.propShape, twin.propShape), isTrue);
      expect(object.ownKeys(), ['a', 'b']);
      object.put('c', 9);
      expect(object.rawGet('c'), 9);
      object.delete('a');
      expect(object.propShape.isDictionary, isTrue);
      expect(object.ownKeys(), ['b', 'c']);
      expect(object.rawGet('b'), 2);
    });

    test('index keys come first and hidden keys stay out', () {
      final object = JsObject()
        ..put('b', 1)
        ..put('2', 2)
        ..put('@@sym#1', 3)
        ..put('a', 4)
        ..put('1', 5);
      expect(object.ownKeys(), ['1', '2', 'b', 'a']);
      expect(object.rawKeys.length, 5);
    });

    test('exotic kinds never share a shape with plain objects', () {
      final array = JsArray(null);
      expect(array.propShape.kind, ShapeKind.array);
      expect(JsObject().propShape.kind, ShapeKind.plain);
    });
  });

  group('objects in scripts', () {
    test('property order, deletion and re-adding', () {
      expect(
        run('''
          const o = {z: 1, a: 2, 10: 'x', 2: 'y'};
          delete o.z; o.z = 3; o.b = 4; delete o.a;
          result = Object.keys(o).join();'''),
        '2,10,z,b',
      );
    });

    test('many keys then lookups through the hash map form', () {
      expect(
        run('''
          const o = {};
          for (let i = 0; i < 200; i++) o['k' + i] = i;
          delete o.k5;
          let sum = 0;
          for (const k in o) sum += o[k];
          result = sum + ':' + Object.keys(o).length + ':' + ('k5' in o);'''),
        '19895:199:false',
      );
    });

    test('same-shaped literals with different values stay separate', () {
      expect(
        run('''
          const a = {x: 1, y: 2}, b = {x: 3, y: 4};
          a.x = 10;
          result = [a.x, a.y, b.x, b.y].join();'''),
        '10,2,3,4',
      );
    });

    test('class instances with conditionally added fields', () {
      expect(
        run('''
          class P { constructor(f) { this.a = 1; if (f) this.b = 2; this.c = 3; } }
          const x = new P(true), y = new P(false);
          result = JSON.stringify([x, y, Object.keys(x), Object.keys(y)]);'''),
        '[{"a":1,"b":2,"c":3},{"a":1,"c":3},["a","b","c"],["a","c"]]',
      );
    });

    test('defineProperty and freeze still work on shaped objects', () {
      expect(
        run(
          '''
          'use strict';
          const o = {a: 1};
          Object.defineProperty(o, 'b', {value: 2, enumerable: false});
          Object.freeze(o);
          let threw = false;
          try { o.a = 5; } catch (e) { threw = true; }
          globalThis.result = [o.a, o.b, Object.keys(o).join(), threw].join();''',
        ),
        '1,2,a,true',
      );
    });
  });
}
