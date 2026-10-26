import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

/// Files in memory, as a profile directory would keep them.
final class _MapStore implements CodeStore {
  final Map<String, Uint8List> files = {};
  var reads = 0;
  var writes = 0;

  @override
  Uint8List? read(String name) {
    reads++;
    return files[name];
  }

  @override
  void write(String name, Uint8List bytes) {
    writes++;
    files[name] = bytes;
  }
}

/// A process that starts with an empty memory cache over [store].
JsHarness run(_MapStore store) =>
    JsHarness()
      ..vm.codeCache = (MemoryCodeCache(codeStore: store)..minStoredLength = 0);

/// Pads [body] past the stored-length threshold the tests leave at zero, and
/// past the lazy threshold, so inner bodies are skipped at parse time.
String library(String body) =>
    '''
  ${List.filled(4, '/* ${'pad ' * 40} */').join('\n')}
  $body''';

void main() {
  group('code snapshot', () {
    test('a script stored by one run is read back by the next', () {
      final store = _MapStore();
      final source = library('''
        function area(r) { var t = 3.14159 * r * r; for (var i = 0; i < 2; i++) { t += 0; } return Math.round(t); }
        result = area(seed);''');
      final first = run(store)..vm.globalObject.put('seed', 2);
      expect(first.run(source), 13);
      expect((first.vm.codeCache as MemoryCodeCache).flush(), 1);
      final second = run(store)..vm.globalObject.put('seed', 10);
      expect(second.run(source), 314);
      expect(store.reads, 2);
      expect(store.files, hasLength(1));
    });

    test('a local compared with undefined is stored and read back', () {
      // Minified code tests locals against `void 0`; the compare-and-jump
      // keeps undefined in the constant pool.
      final store = _MapStore();
      final source = library('''
        function pick(a, b) { var x = a; if (x === void 0) { return b; } if (x == null) { return -b; } return x; }
        result = [pick(undefined, 1), pick(null, 2), pick(3, 4)].join();''');
      final first = run(store);
      expect(first.run(source), '1,-2,3');
      expect((first.vm.codeCache as MemoryCodeCache).flush(), 1);
      final second = run(store);
      expect(second.run(source), '1,-2,3');
      expect(store.reads, 2);
    });

    test('functions the first run never called compile in the next', () {
      final store = _MapStore();
      final slow = List.filled(30, 'n = n * 3 % 1000003;').join(' ');
      final source = library('''
        var lib = (function () {
          function used(n) { $slow return n; }
          function unused(n) { $slow var inner = function (m) { $slow return m + n; }; return inner(n); }
          return { used: used, unused: unused };
        })();
        result = lib.used(7);''');
      final first = run(store);
      final expected = first.run(
        '$source; result = [lib.used(7), lib.unused(5)].join();',
      );
      final fresh = run(_MapStore());
      fresh.run(source);
      expect(
        fresh.run('result = [lib.used(7), lib.unused(5)].join();'),
        expected,
      );

      final writer = run(store);
      writer.run(source);
      (writer.vm.codeCache as MemoryCodeCache).flush();
      final reader = run(store);
      reader.run(source);
      expect(
        reader.run('result = [lib.used(7), lib.unused(5)].join();'),
        expected,
      );
      expect(reader.run('result = lib.unused.toString().length > 20;'), true);
    });

    test('a pending function inside a stored one compiles in the next', () {
      final store = _MapStore();
      final slow = List.filled(30, 'n = n * 7 % 1000003;').join(' ');
      final source = library('''
        function outer(n) {
          $slow
          var inner = function (m) { $slow return m * 2 + n; };
          if (n < 0) return 0;
          return inner(n);
        }
        result = outer(-1);''');
      final expected = run(_MapStore()).run('$source result = outer(3);');
      final writer = run(store)..run(source);
      (writer.vm.codeCache as MemoryCodeCache).flush();
      final reader = run(store)..run(source);
      expect(reader.run('result = outer(3);'), expected);
    });

    test('modules are stored with what the loader needs', () {
      final store = _MapStore();
      final padding = '/* ${'pad ' * 600} */';
      DomHarness load() {
        final page = DomHarness(
          '<html><head><script type="module" src="main.js"></script></head><body></body></html>',
          scripts: {
            'main.js':
                '$padding import { count, inc } from "./counter.js"; export * from "./counter.js"; inc(); inc(); console.log(count);',
            'counter.js':
                '$padding export let count = 0; export function inc() { count++ }',
          },
        );
        page.runtime.vm.codeCache = MemoryCodeCache(codeStore: store);
        return page.load();
      }

      final first = load();
      expect((first.runtime.vm.codeCache as MemoryCodeCache).flush(), 2);
      final second = load();
      expect(second.logs, ['2']);
      expect(second.reports, isEmpty);
      expect(store.reads, 4);
      expect(store.writes, 2);
    });

    test('a later flush writes the functions compiled since', () {
      final store = _MapStore();
      final body = List.filled(30, 'n = n + 1;').join(' ');
      final source = library('function later(n) { $body return n; }');
      final js = run(store)..run(source);
      final cache = (js.vm.codeCache as MemoryCodeCache)..minStoredLength = 200;
      expect(cache.flush(), 1);
      final before = store.files.values.single.length;
      expect(cache.flush(), 0);
      expect(js.run('result = later(1);'), 31);
      expect(cache.flush(), 1);
      expect(store.files.values.single.length, greaterThan(before));
      expect(run(store).run('$source result = later(2);'), 32);
    });

    test('constants of every kind come back as they were', () {
      final store = _MapStore();
      final source = library(r'''
        function tag(strings) { return strings; }
        function site() { return tag`a${1}b\u{1F600}`; }
        var big = 123456789012345678901234567890n * -1n;
        var re = /a(b+)c/gi;
        var floats = [0.5, -0, NaN, 1e300, 4294967296, -2147483649];
        var odd = '\ud800x';
        function scoped(x) { return eval('x + 1'); }
        result = [String(big), re.source + re.flags, String(1 / floats[1]),
          floats.slice(2).join(), odd.length, site() === site(),
          site().raw.join('|'), scoped(41)].join(';');''');
      final expected = run(_MapStore()).run(source);
      final writer = run(store)..run(source);
      expect((writer.vm.codeCache as MemoryCodeCache).flush(), 1);
      expect(run(store).run(source), expected);
    });

    test('bytes for another source, or damaged ones, are not used', () {
      final store = _MapStore();
      final source = library('result = "first";');
      final other = library('result = "other";');
      final writer = run(store)..run(source);
      (writer.vm.codeCache as MemoryCodeCache).flush();
      final bytes = store.files.values.single;
      final otherKey = CodeKey.of(
        other,
        CodeMode.script,
        defaultLazyBodyThreshold,
      );
      store.files[otherKey.name] = bytes;
      expect(run(store).run(other), 'other');
      final damaged = Uint8List.sublistView(bytes, 0, bytes.length - 3);
      store.files[CodeKey.of(
            source,
            CodeMode.script,
            defaultLazyBodyThreshold,
          ).name] =
          damaged;
      expect(run(store).run(source), 'first');
    });

    test('read back code is a list of its own, not a view of the bytes', () {
      final source = library('function f(a) { return a + 1; } result = f(1);');
      final template = JsHarness().vm.compile(source);
      final bytes = CodeSnapshot.encode(template, source);
      expect(bytes, isNotNull);
      final read = CodeSnapshot.decode(
        bytes ?? Uint8List(0),
        source,
        () => template,
      );
      final code = read?.template.code;
      expect(code?.runtimeType, Int32List(0).runtimeType);
      expect(code, template.code);
    });

    test('short scripts stay out of the store', () {
      final store = _MapStore();
      final js = JsHarness()..vm.codeCache = MemoryCodeCache(codeStore: store);
      js.run('result = 1;');
      expect((js.vm.codeCache as MemoryCodeCache).flush(), 0);
      expect(store.reads, 0);
    });

    test('the format is the same every time it is asked for', () {
      expect(CodeSnapshot.format, CodeSnapshot.format);
      expect(CodeSnapshot.format, greaterThan(0));
    });

    test('a library read from the store loads faster than one compiled', () {
      final buffer = StringBuffer();
      for (var index = 0; index < 3000; index++) {
        buffer.write(
          'function f$index(a, b) { var t = a * $index + b; if (t > 10 && a) { t -= b; } return t; }\n',
        );
      }
      buffer.write('result = f2999(1, 2);');
      final source = buffer.toString();
      final store = _MapStore();
      int timed() {
        final js = run(store);
        final watch = Stopwatch()..start();
        js.run(source);
        final elapsed = watch.elapsedMicroseconds;
        (js.vm.codeCache as MemoryCodeCache).flush();
        return elapsed;
      }

      var cold = timed();
      for (var round = 0; round < 3; round++) {
        store.files.clear();
        final again = timed();
        if (again < cold) cold = again;
      }
      var warm = timed();
      for (var round = 0; round < 3; round++) {
        final again = timed();
        if (again < warm) warm = again;
      }
      speed.report('library load, compiled', cold / 1000);
      speed.report('library load, from the store', warm / 1000);
      expect(warm * 2, lessThan(cold));
    });
  });
}
