import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

void main() {
  test('a change at any position of the source changes the key', () {
    const source = 'var answer = 42; // é ✓';
    final key = CodeKey.of(source, CodeMode.script, 96);
    expect(CodeKey.of(source, CodeMode.script, 96), key);
    for (var index = 0; index < source.length; index++) {
      final changed = source.replaceRange(
        index,
        index + 1,
        String.fromCharCode(source.codeUnitAt(index) ^ 1),
      );
      expect(
        CodeKey.of(changed, CodeMode.script, 96).hash,
        isNot(key.hash),
        reason: 'position $index',
      );
    }
    expect(CodeKey.of('$source ', CodeMode.script, 96), isNot(key));
    expect(CodeKey.of(source, CodeMode.module, 96), isNot(key));
  });

  test('the key of the bytes of a script is the key of its text', () {
    for (final source in [
      '',
      'a',
      'var x = 1;',
      'var answer = 42; // é ✓',
      '\uFEFFvar bom = 1;',
      'console.log("😀");',
    ]) {
      final bytes = Uint8List.fromList(utf8.encode(source));
      // What runs is the text decoded as a script file is.
      final decoded = utf8.decode(bytes, allowMalformed: true);
      for (final mode in CodeMode.values) {
        expect(
          CodeKey.ofBytes(bytes, mode, 96),
          CodeKey.of(decoded, mode, 96),
          reason: source,
        );
      }
    }
    final malformed = Uint8List.fromList([0x61, 0xff, 0x62, 0x63, 0x64]);
    expect(
      CodeKey.ofBytes(malformed, CodeMode.script, 96),
      CodeKey.of(
        utf8.decode(malformed, allowMalformed: true),
        CodeMode.script,
        96,
      ),
    );
  });

  test('a page-sized script is keyed quickly', () {
    final source = List.filled(
      20000,
      'function f(a) { return a + 1; }\n',
    ).join();
    var fastest = double.infinity;
    for (var round = 0; round < 5; round++) {
      final watch = Stopwatch()..start();
      CodeKey.of(source, CodeMode.script, 96);
      final ms = watch.elapsedMicroseconds / 1000;
      if (ms < fastest) fastest = ms;
    }
    speed.report('key of a 640 KB script', fastest);
    expect(fastest, lessThan(5));
  });
}
