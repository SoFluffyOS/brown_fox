import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

JsHarness realm(ScriptCodeCache? cache) => JsHarness()..vm.codeCache = cache;

/// Hands back one entry for every key, as a store whose hash collided would.
final class _Colliding implements ScriptCodeCache {
  _Colliding(this.entry);

  final CachedCode entry;
  var stores = 0;

  @override
  CachedCode? lookup(CodeKey key) => entry;

  @override
  void store(CodeKey key, CachedCode code) => stores++;

  @override
  CachedCode? restore(
    CodeKey key,
    String source,
    FunctionTemplate Function() rebuild,
  ) => null;
}

void main() {
  group('code cache', () {
    test('a script seen before is compiled once and runs in each realm', () {
      final cache = MemoryCodeCache();
      const source = '''
        var runs = (globalThis.runs || 0) + 1;
        function area(r) { return Math.round(3.14159 * r * r); }
        result = runs + ':' + area(seed);''';
      final first = realm(cache)..vm.globalObject.put('seed', 2);
      final second = realm(cache)..vm.globalObject.put('seed', 10);
      expect(first.run(source), '1:13');
      expect(cache.length, 1);
      expect(second.run(source), '1:314');
      expect(first.run(source), '2:13');
      expect(cache.length, 1);
    });

    test('property caches and global slots stay with their own realm', () {
      final cache = MemoryCodeCache();
      const source = '''
        function read(o) { return o.k + o.j + label; }
        var total = '';
        for (var i = 0; i < 3; i++) total += read(make(i));
        result = total;''';
      final first = realm(cache);
      first.run('var label = "A"; function make(i) { return {k: i, j: 1}; }');
      final second = realm(cache);
      second.run(
        'var label = "B"; function make(i) { return {j: "x", k: i * 2}; }',
      );
      expect(first.run(source), '1A2A3A');
      expect(second.run(source), '0xB2xB4xB');
      expect(first.run(source), '1A2A3A');
    });

    test('a lazily compiled body compiles once for every realm', () {
      final cache = MemoryCodeCache();
      final body = List.filled(40, 'n = n * 3 % 1000003;').join(' ');
      final source =
          'function slow(n) { $body return n; } result = typeof slow;';
      final first = realm(cache);
      final second = realm(cache);
      expect(first.run(source), 'function');
      expect(second.run(source), 'function');
      final before = cache.bytes;
      expect(second.run('result = slow(7);'), first.run('result = slow(7);'));
      cache.lookup(
        CodeKey.of(source, CodeMode.script, defaultLazyBodyThreshold),
      );
      expect(cache.bytes, greaterThan(before));
    });

    test('each realm builds its own tagged template objects', () {
      final cache = MemoryCodeCache();
      const source =
          'function tag(s) { return s; } function site() { return tag`a\${1}b`; } result = site() === site();';
      final first = realm(cache);
      final second = realm(cache);
      expect(first.run(source), true);
      expect(second.run(source), true);
      first.run('var mine = site();');
      second.run('var mine = site();');
      expect(first.run('result = mine === site();'), true);
      expect(
        first.vm.globalObject.lookup('mine'),
        isNot(same(second.vm.globalObject.lookup('mine'))),
      );
    });

    test('an entry whose source differs is not used', () {
      final other = realm(null)..vm.compile('result = "wrong";');
      final colliding = _Colliding(
        CachedCode.script('result = "wrong";', other.vm.compile('result = 0')),
      );
      expect(realm(colliding).run('result = "right";'), 'right');
      expect(colliding.stores, 1);
    });

    test('the cache keeps the most recent entries within its budget', () {
      final cache = MemoryCodeCache(maxBytes: 6000);
      for (var index = 0; index < 20; index++) {
        realm(cache).run('result = $index + ${'1 + ' * 40}0;');
      }
      expect(cache.bytes, lessThanOrEqualTo(6000));
      expect(cache.length, inInclusiveRange(1, 19));
      final latest = CodeKey.of(
        'result = 19 + ${'1 + ' * 40}0;',
        CodeMode.script,
        defaultLazyBodyThreshold,
      );
      expect(cache.lookup(latest), isNotNull);
      final huge = 'result = "${'x' * 4000}";';
      realm(cache).run(huge);
      expect(
        cache.lookup(
          CodeKey.of(huge, CodeMode.script, defaultLazyBodyThreshold),
        ),
        isNull,
      );
    });

    test('code let go of over the budget is found again while it runs', () {
      final cache = MemoryCodeCache(maxBytes: 6000);
      final kept = 'result = "kept" + ${'1 + ' * 40}0;';
      realm(cache).run(kept);
      final key = CodeKey.of(kept, CodeMode.script, defaultLazyBodyThreshold);
      final first = cache.lookup(key)?.script;
      for (var index = 0; index < 20; index++) {
        realm(cache).run('result = $index + ${'1 + ' * 40}0;');
      }
      expect(cache.bytes, lessThanOrEqualTo(6000));
      expect(cache.knows(key), isTrue);
      final again = cache.lookup(key);
      expect(again?.source, kept);
      expect(first, isNotNull);
      expect(identical(again?.script, first), isTrue);
    });

    test('an interpreter counts the source it was given', () {
      final js = realm(MemoryCodeCache());
      js.run('result = 1;');
      js.run('result = 1;');
      expect(js.vm.scriptChars, 'result = 1;'.length * 2);
    });

    test('eager and lazy compiles are kept apart', () {
      final cache = MemoryCodeCache();
      final vm = realm(cache).vm;
      vm.compile('var a = 1;');
      vm.compile('var a = 1;', lazy: false);
      expect(cache.length, 2);
    });

    test('a page loaded again shares its modules and keeps its state', () {
      MemoryCodeCache.shared.clear();
      DomHarness load() => DomHarness(
        '<html><head><script type="module" src="main.js"></script></head><body></body></html>',
        scripts: {
          'main.js':
              'import { count, inc, tag } from "./counter.js"; inc(); inc(); console.log(count, tag`t` === tag`t`);',
          'counter.js':
              'export let count = 0; export function inc() { count++ } export function tag(s) { return s; }',
        },
      ).load();
      final first = load();
      final cached = MemoryCodeCache.shared.length;
      final second = load();
      expect(first.logs, ['2 false']);
      expect(second.logs, ['2 false']);
      expect(MemoryCodeCache.shared.length, cached);
      expect(first.reports, isEmpty);
      expect(second.reports, isEmpty);
    });

    test(
      'a lookup measures the entry again only after a function compiled',
      () {
        final cache = MemoryCodeCache();
        final library = StringBuffer();
        for (var index = 0; index < 3000; index++) {
          library.write('function f$index(a) { return a + $index; }\n');
        }
        final source = library.toString();
        realm(cache).run(source);
        final key = CodeKey.of(
          source,
          CodeMode.script,
          defaultLazyBodyThreshold,
        );
        final bytes = cache.bytes;
        var fastest = double.infinity;
        for (var round = 0; round < 3; round++) {
          final watch = Stopwatch()..start();
          for (var lookup = 0; lookup < 200; lookup++) {
            cache.lookup(key);
          }
          fastest = switch (watch.elapsedMicroseconds / 1000 < fastest) {
            true => watch.elapsedMicroseconds / 1000,
            false => fastest,
          };
        }
        speed.report('200 lookups of a 3,000-function script', fastest);
        expect(cache.bytes, bytes);
        // Walking 3,000 compiled functions on each lookup took about 10 ms.
        expect(fastest, lessThan(2));
      },
    );

    test('a library loads faster the second time', () {
      final cache = MemoryCodeCache();
      final library = StringBuffer();
      for (var index = 0; index < 3000; index++) {
        library.write(
          'function f$index(a, b) { var t = a * $index + b; if (t > 10 && a) { t -= b; } return t; }\n',
        );
      }
      library.write('result = f2999(1, 2);');
      final source = library.toString();
      int timed() {
        final js = realm(cache);
        final watch = Stopwatch()..start();
        js.run(source);
        return watch.elapsedMicroseconds;
      }

      final cold = timed();
      var warm = timed();
      for (var round = 0; round < 3; round++) {
        final again = timed();
        if (again < warm) warm = again;
      }
      speed.report('library load, cold', cold / 1000);
      speed.report('library load, cached', warm / 1000);
      expect(warm * 2, lessThan(cold));
    });
  });
}
