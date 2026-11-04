import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

Future<void> _turns(int count) async {
  for (var turn = 0; turn < count; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('scripts past their slice continue in later tasks, in order', () async {
    final dom = DomHarness(
      '<script>console.log("one")</script>'
      '<script>console.log("two")</script>'
      '<script defer src="d.js"></script>'
      '<script>document.addEventListener("DOMContentLoaded", () => '
      'console.log("dcl"));'
      'window.addEventListener("load", () => console.log("load"))</script>',
      scripts: {'d.js': 'console.log("defer")'},
    );
    var completions = 0;
    dom.runtime
      ..scriptSlice = Duration.zero
      ..onDocumentComplete = (() => completions++);
    dom.load();
    // The first script used the slice; the rest wait for the event loop.
    expect(dom.logs, ['one']);
    expect(dom.runtime.isDocumentComplete, isFalse);
    await _turns(10);
    expect(dom.logs, ['one', 'two', 'defer', 'dcl', 'load']);
    expect(dom.runtime.isDocumentComplete, isTrue);
    expect(completions, 1);
    expect(dom.runtime.documentScriptMicros, greaterThan(0));
  });

  test('a slice runs scripts until its time is used', () async {
    final dom = DomHarness(
      // Work that takes longer than the slice on the wall clock: the
      // harness's Date stands on its fake clock.
      '<script>for (var i = 0; i < 2000000; i++) {}'
      'console.log("slow")</script>'
      '<script>console.log("next")</script>',
    );
    dom.runtime.scriptSlice = const Duration(milliseconds: 4);
    dom.load();
    expect(dom.logs, ['slow']);
    await _turns(3);
    expect(dom.logs, ['slow', 'next']);
  });

  test('without a slice every script runs before load returns', () {
    final dom = DomHarness(
      '<script>console.log("a")</script><script>console.log("b")</script>',
    );
    var completions = 0;
    dom.runtime.onDocumentComplete = () => completions++;
    dom.load();
    expect(dom.logs, ['a', 'b']);
    expect(completions, 1);
  });

  test(
    'a page left while its scripts are sliced runs no more of them',
    () async {
      final dom = DomHarness(
        '<script>console.log("a")</script><script>console.log("b")</script>',
      );
      dom.runtime.scriptSlice = Duration.zero;
      dom.load();
      dom.runtime.runDocument(dom.parsed);
      await _turns(5);
      // The second run replaced the first, whose "b" never ran.
      expect(dom.logs.where((line) => line == 'b'), hasLength(1));
    },
  );
}
