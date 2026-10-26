import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('a string handler of setTimeout runs as script in the global scope', () {
    final harness = DomHarness('<html><body></body></html>')..load();
    harness.run(
      'var count = 0;'
      '(function () { var count = 100; setTimeout("count += 1", 0); })();',
    );
    harness.advance(1);
    expect(harness.show('result = count'), '1');
  });

  test('a string handler of setInterval runs every time', () {
    final harness = DomHarness('<html><body></body></html>')..load();
    harness.run(
      'var ticks = 0;'
      'var id = setInterval("ticks += 1; if (ticks === 3) clearInterval(id)", '
      '10);',
    );
    for (var step = 0; step < 6; step++) {
      harness.advance(10);
    }
    expect(harness.show('result = ticks'), '3');
  });

  test(
    'a handler that is neither a function nor a string runs as its text',
    () {
      final harness = DomHarness('<html><body></body></html>')..load();
      harness.run(
        'var seen = 0;'
        'setTimeout({ toString() { return "seen = 7"; } }, 0);',
      );
      harness.advance(1);
      expect(harness.show('result = seen'), '7');
    },
  );

  test('a syntax error in a string handler is reported, not thrown', () {
    final harness = DomHarness('<html><body></body></html>')..load();
    harness.run('setTimeout("this is not script", 0); var after = 1;');
    harness.advance(1);
    expect(harness.show('result = after'), '1');
    expect(harness.reports.any((text) => text.contains('SyntaxError')), isTrue);
  });
}
