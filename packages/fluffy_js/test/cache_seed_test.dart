import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Files in memory, as a profile directory would keep them.
final class _MapStore implements CodeStore {
  final Map<String, Uint8List> files = {};

  @override
  Uint8List? read(String name) => files[name];

  @override
  void write(String name, Uint8List bytes) => files[name] = bytes;
}

/// A script long enough for the store, whose function reads and writes own
/// properties and builds an object literal at sites of its own.
String _script(String call) =>
    '''
  ${List.filled(4, '/* ${'pad ' * 40} */').join('\n')}
  function work(o) {
    var made = {a: o.a, b: o.b, c: 0};
    for (var i = 0; i < 3; i++) { made.c = made.c + o.a * o.b; }
    return made.a + made.b + made.c;
  }
  result = $call;''';

/// The sites of [template] and the functions inside it whose cache holds an
/// entry before any code runs.
int _seeded(FunctionTemplate template) {
  var count = 0;
  for (final cache in template.caches) {
    if (cache != null) count++;
  }
  for (final inner in template.functions) {
    if (!inner.isPending) count += _seeded(inner);
  }
  return count;
}

JsHarness _harness(ScriptCodeCache cache) => JsHarness()..vm.codeCache = cache;

void main() {
  group('property cache seeds', () {
    test('a second run of cached code misses fewer property lookups', () {
      final cache = MemoryCodeCache();
      final source = _script('work({a: 2, b: 3})');
      final first = _harness(cache);
      expect(first.run(source), 23);
      final second = _harness(cache);
      expect(second.run(source), 23);
      expect(first.vm.propertyMisses, greaterThan(8));
      expect(
        second.vm.propertyMisses,
        lessThanOrEqualTo(first.vm.propertyMisses - 8),
      );
    });

    test('a realm copy starts from what the copy before it learned', () {
      final cache = MemoryCodeCache();
      final source = _script('work({a: 2, b: 3})');
      expect(_seeded(_harness(cache).vm.compile(source)), 0);
      _harness(cache).run(source);
      expect(_seeded(_harness(cache).vm.compile(source)), greaterThan(0));
    });

    test('a seed that does not fit the objects a site meets is a miss', () {
      final cache = MemoryCodeCache();
      _harness(cache).run(_script('work({a: 2, b: 3})'));
      // Other shapes at the same sites: the extra key comes first, the
      // properties are accessors, the object is frozen.
      final source = _script('''
        [work({z: 0, a: 1, b: 1}),
         work({get a() { return 4; }, b: 1}),
         work(Object.freeze({a: 1, b: 2})),
         work({a: 2, b: 3})].join()''');
      final second = _harness(cache);
      expect(second.run(source), '5,17,9,23');
      expect(_harness(cache).run(source), '5,17,9,23');
    });

    test('a seed that missed leaves the site with what it met instead', () {
      final cache = MemoryCodeCache();
      _harness(cache).run(_script('work({a: 2, b: 3})'));
      final js = _harness(cache);
      final template = js.vm.compile(_script('work({z: 0, a: 1, b: 1})'));
      js.vm.callFunction(
        JsClosure(js.vm.functionProto, template, JsClosure.noUpvalues),
        js.vm.globalObject,
        const [],
      );
      expect(js.vm.globalObject.lookup('result'), 5);
      final work = template.functions.single;
      final entries = [for (final site in work.caches) ?site];
      expect(entries, isNotEmpty);
      for (final site in entries) {
        expect(site.isSeed, isFalse);
        expect(site.next, isNull);
      }
    });

    test('seeds go to the code store and come back with the code', () {
      final store = _MapStore();
      final source = _script('work({a: 2, b: 3})');
      final first = _harness(
        MemoryCodeCache(codeStore: store)..minStoredLength = 0,
      );
      expect(first.run(source), 23);
      expect((first.vm.codeCache as MemoryCodeCache).flush(), 1);
      final fresh = MemoryCodeCache(codeStore: store)..minStoredLength = 0;
      expect(_seeded(_harness(fresh).vm.compile(source)), greaterThan(0));
      final second = _harness(fresh);
      expect(second.run(source), 23);
      expect(
        second.vm.propertyMisses,
        lessThanOrEqualTo(first.vm.propertyMisses - 8),
      );
    });
  });
}
