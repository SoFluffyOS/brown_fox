import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

ScriptRuntime build(DocumentArena arena) =>
    ScriptRuntime(arena: arena, environment: HeadlessEnvironment());

void main() {
  test('a page script world is built quickly once the engine is warm', () {
    final arena = DocumentArena(AtomTable());
    HtmlParser(arena).parse(const StringSourceText('<p id="p">x</p>'));
    for (var round = 0; round < 20; round++) {
      build(arena).dispose();
    }
    var fastest = double.infinity;
    for (var round = 0; round < 5; round++) {
      final watch = Stopwatch()..start();
      for (var index = 0; index < 20; index++) {
        build(arena).dispose();
      }
      final each = watch.elapsedMicroseconds / 20 / 1000;
      if (each < fastest) fastest = each;
    }
    // ignore: avoid_print
    print('script world: ${fastest.toStringAsFixed(2)} ms');
    expect(fastest, lessThan(4));
  });
}
