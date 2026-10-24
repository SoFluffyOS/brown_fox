import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the queue tells when its next timer is due and whether frames wait',
    () {
      final dom = DomHarness('<p></p>');
      final timers = dom.runtime.timers;
      expect(timers.nextDue, isNull);
      dom.run('setTimeout(() => {}, 3000); setTimeout(() => {}, 500);');
      expect(timers.nextDue, 500);
      expect(timers.hasFrames, isFalse);
      dom.run('requestAnimationFrame(() => {});');
      expect(timers.hasFrames, isTrue);
      dom.advance(600);
      expect([timers.nextDue, timers.hasFrames], [3000, false]);
      dom.advance(3000);
      expect(timers.nextDue, isNull);
    },
  );
}
