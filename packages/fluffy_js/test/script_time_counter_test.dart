import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// Runs a busy loop of about [ms] milliseconds of wall time.
String busy(int ms) =>
    'var until = Date.now() + $ms; var spins = 0;'
    'while (Date.now() < until && spins < 50000000) spins++;';

void main() {
  group('the script time of a page', () {
    test('counts a task that runs in one go', () {
      final dom = DomHarness('<body></body>');
      final before = dom.runtime.scriptMicros;
      dom.runtime.runScript(busy(20));
      expect(dom.runtime.scriptMicros - before, greaterThanOrEqualTo(15000));
    });

    test('counts every turn of a task its slice stopped', () async {
      final dom = DomHarness('<body></body>');
      dom.runtime
        ..runsTasksBetweenFrames = true
        ..taskSlice = const Duration(milliseconds: 2);
      final before = dom.runtime.scriptMicros;
      dom.runtime.runScript(busy(30));
      final firstTurn = dom.runtime.scriptMicros - before;
      expect(dom.runtime.isBusy, isTrue);
      var turns = 0;
      while (dom.runtime.isBusy && turns < 2000) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        turns++;
      }
      expect(dom.runtime.isBusy, isFalse);
      final total = dom.runtime.scriptMicros - before;
      expect(firstTurn, lessThan(15000));
      expect(total, greaterThanOrEqualTo(25000));
    });

    test('leaves out the style and layout a task forced, which the host '
        'counts as its own', () {
      final dom = DomHarness('<body></body>');
      // The host's count moves on by 18 ms while the task runs, as a
      // layout a geometry read forced moves it.
      var reads = 0;
      dom.runtime.hostWorkMicros = () => switch (reads++) {
        0 => 0,
        _ => 18000,
      };
      final before = dom.runtime.scriptMicros;
      dom.runtime.runScript(busy(20));
      final spent = dom.runtime.scriptMicros - before;
      expect(spent, lessThan(6000));
      expect(spent, greaterThan(0));
    });
  });
}
