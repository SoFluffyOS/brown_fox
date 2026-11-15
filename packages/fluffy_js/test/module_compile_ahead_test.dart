import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// A function whose body is long enough to be compiled at its first call.
String _long(String name, int value) =>
    'function $name() { var text = "${'x' * 120}";'
    ' return text.length - ${120 - value}; }';

void main() {
  test('with a script slice a module that arrives has its top-level '
      'functions compiled in turns of their own before it runs', () async {
    final files = {
      'main.js':
          '${_long('a', 1)}${_long('b', 2)}${_long('c', 3)}'
          'console.log("sum " + (a() + b() + c()));',
    };
    final waiting = <String, void Function(String?)>{};
    final dom = DomHarness('<script type="module" src="main.js"></script>');
    dom.runtime
      ..scriptSlice = Duration.zero
      ..loadScriptAsync = ((src, done) => waiting[src] = done);
    dom.load();
    waiting.remove('main.js')?.call(files['main.js']);
    expect(dom.logs, isEmpty);
    var turns = 0;
    while (dom.logs.isEmpty && turns < 100) {
      await Future<void>.delayed(Duration.zero);
      turns++;
    }
    expect(dom.logs, ['sum 6']);
    expect(dom.runtime.modules.bodiesAhead, 3);
    // The wrapper and each body in a turn of its own, then the run.
    expect(turns, greaterThanOrEqualTo(4));
    expect(dom.reports, isEmpty);
  });

  test('without a script slice the module runs as its file arrives', () {
    final waiting = <String, void Function(String?)>{};
    final dom = DomHarness('<script type="module" src="main.js"></script>');
    dom.runtime.loadScriptAsync = ((src, done) => waiting[src] = done);
    dom.load();
    waiting
        .remove('main.js')
        ?.call('${_long('a', 4)}console.log("ran " + a());');
    expect(dom.logs, ['ran 4']);
    expect(dom.runtime.modules.bodiesAhead, 0);
  });

  test('a body that does not compile is reported when it is called', () async {
    final waiting = <String, void Function(String?)>{};
    final dom = DomHarness('<script type="module" src="main.js"></script>');
    dom.runtime
      ..scriptSlice = Duration.zero
      ..loadScriptAsync = ((src, done) => waiting[src] = done);
    dom.load();
    waiting
        .remove('main.js')
        ?.call(
          'function bad() { var text = "${'y' * 120}"; return let let; }'
          'console.log("before"); bad();',
        );
    for (var turn = 0; turn < 100 && dom.reports.isEmpty; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(dom.logs.first, 'before');
    expect(dom.reports.join(), contains('SyntaxError'));
  });
}
