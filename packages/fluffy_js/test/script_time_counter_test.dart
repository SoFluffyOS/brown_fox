import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// A clock that moves on by [step] microseconds each time it is read, so
/// the time a task is counted for is the same whatever the machine is doing.
int Function() steppingClock(int step) {
  var now = 0;
  return () => now += step;
}

/// A loop of a fixed amount of work, far more than one slice holds.
const spins = 'var spins = 0; while (spins < 400000) spins++;';

void main() {
  group('the script time of a page', () {
    test('counts a task that runs in one go', () {
      final dom = DomHarness('<body></body>');
      dom.runtime.scriptClockMicros = steppingClock(5000);
      final before = dom.runtime.scriptMicros;
      dom.runtime.runScript(spins);
      expect(dom.runtime.scriptMicros - before, 5000);
    });

    test('counts every turn of a task its slice stopped', () async {
      final dom = DomHarness('<body></body>');
      dom.runtime
        ..scriptClockMicros = steppingClock(1000)
        ..runsTasksBetweenFrames = true
        ..taskSlice = const Duration(milliseconds: 1);
      final before = dom.runtime.scriptMicros;
      dom.runtime.runScript(spins);
      final firstTurn = dom.runtime.scriptMicros - before;
      expect(dom.runtime.isBusy, isTrue);
      var turns = 0;
      while (dom.runtime.isBusy && turns < 2000) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        turns++;
      }
      expect(dom.runtime.isBusy, isFalse);
      final total = dom.runtime.scriptMicros - before;
      expect(firstTurn, 1000);
      expect(total, 1000 * (dom.vm.suspensions + 1));
      expect(total, greaterThan(firstTurn));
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
      dom.runtime.scriptClockMicros = steppingClock(20000);
      final before = dom.runtime.scriptMicros;
      dom.runtime.runScript(spins);
      expect(dom.runtime.scriptMicros - before, 2000);
    });
  });
}
