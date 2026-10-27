import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Counts what reaches the cache, to tell a compile here from a hit.
final class _CountingCache implements ScriptCodeCache {
  final MemoryCodeCache inner = MemoryCodeCache();
  var stores = 0;
  var hits = 0;

  @override
  CachedCode? lookup(CodeKey key) {
    final found = inner.lookup(key);
    if (found != null) hits++;
    return found;
  }

  @override
  void store(CodeKey key, CachedCode code) {
    stores++;
    inner.store(key, code);
  }

  @override
  CachedCode? restore(
    CodeKey key,
    String source,
    FunctionTemplate Function() rebuild,
  ) => null;
}

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

/// A script with bodies long enough to be compiled on their first call, and
/// loops that end on their own.
final String _script = [
  'var log = [];',
  for (var index = 0; index < 40; index++)
    'function step$index(x) { var total = 0; '
        'for (var i = 0; i < 20; i++) { total += (x * $index + i) % 7; } '
        'log.push("é$index"); return total; }',
  'var sum = 0;',
  'for (var n = 0; n < 40; n++) { sum += globalThis["step" + n](n); }',
  'result = sum + ":" + log.length + ":" + log[3] + ":" + `t${1 + 1}`;',
].join('\n');

void main() {
  late ScriptCompileWorker worker;

  setUp(() async => worker = await ScriptCompileWorker.spawn());
  tearDown(() => worker.close());

  test('a script compiled on the worker runs here as if compiled here, and '
      'running it compiles nothing', () async {
    final expected = JsHarness().run(_script);
    final compiled = await worker.compileBytes(_bytes(_script));
    if (compiled == null) fail('the worker did not compile the script');
    expect(compiled.source, _script);
    final cache = _CountingCache();
    compiled.storeIn(cache);
    expect(cache.stores, 1);
    final harness = JsHarness()..vm.codeCache = cache;
    expect(harness.run(_script), expected);
    expect(cache.stores, 1);
    expect(cache.hits, greaterThanOrEqualTo(1));
    // A second realm takes the same code, with caches of its own.
    final again = JsHarness()..vm.codeCache = cache;
    expect(again.run(_script), expected);
    expect(cache.stores, 1);
  });

  test(
    'a module compiled on the worker is the unit the interpreter takes',
    () async {
      const source =
          'export const answer = 6 * 7; export function twice(x) '
          '{ return x * 2; }';
      final compiled = await worker.compileBytes(_bytes(source), module: true);
      if (compiled == null) fail('the worker did not compile the module');
      final unit = compiled.module;
      expect(unit, isNotNull);
      expect(compiled.moduleWrapper, isNotNull);
      final cache = _CountingCache();
      compiled.storeIn(cache);
      final harness = JsHarness()..vm.codeCache = cache;
      expect(identical(harness.vm.parseModule(source), unit), isTrue);
      expect(cache.stores, 1);
    },
  );

  test('code the cache holds already is kept', () async {
    final cache = _CountingCache();
    JsHarness()
      ..vm.codeCache = cache
      ..run(_script);
    expect(cache.stores, 1);
    final compiled = await worker.compileBytes(_bytes(_script));
    compiled?.storeIn(cache);
    expect(cache.stores, 1);
  });

  test('a script that does not parse comes back as nothing', () async {
    expect(await worker.compileBytes(_bytes('function (')), isNull);
  });

  test('a closed worker compiles nothing', () async {
    worker.close();
    expect(worker.isClosed, isTrue);
    expect(await worker.compileBytes(_bytes(_script)), isNull);
  });

  test('scripts under the threshold stay where they run', () {
    expect(ScriptCompileWorker.shouldCompile(100), isFalse);
    expect(
      ScriptCompileWorker.shouldCompile(ScriptCompileWorker.minimumLength),
      isTrue,
    );
  });

  test('a small script goes to the worker only while nothing waits', () {
    const small = ScriptCompileWorker.idleLength;
    expect(worker.takes(small - 1), isFalse);
    expect(worker.takes(small), isTrue);
    final waiting = worker.compileBytes(_bytes(_script));
    expect(worker.takes(small), isFalse);
    expect(worker.takes(ScriptCompileWorker.minimumLength), isTrue);
    return waiting;
  });

  test('code known where the script runs is not compiled again', () async {
    final cache = MemoryCodeCache();
    final first = await worker.compileBytes(
      _bytes(_script),
      known: cache.knows,
    );
    if (first == null) fail('the worker did not compile the script');
    expect(first.script, isNotNull);
    first.storeIn(cache);
    final again = await worker.compileBytes(
      _bytes(_script),
      known: cache.knows,
    );
    if (again == null) fail('the worker did not answer');
    expect(again.source, _script);
    expect(again.script, isNull);
    final harness = JsHarness()..vm.codeCache = cache;
    expect(harness.run(_script), JsHarness().run(_script));
  });
}
