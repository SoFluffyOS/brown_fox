import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// Lets the event loop run the tasks the runtime woke for.
Future<void> idle() async {
  for (var turn = 0; turn < 20; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String value(DomHarness dom, String expression) =>
    dom.show('result = $expression;');

DomHarness hiddenPage() {
  final dom = DomHarness('<p></p>');
  dom.runtime.runsTasksBetweenFrames = true;
  dom.advance(1000);
  dom.runtime.setVisible(visible: false);
  return dom;
}

void main() {
  group('a page out of sight', () {
    test('runs zero-delay timeouts only at its background ticks', () async {
      final dom = hiddenPage();
      dom.run('var fired = 0; setTimeout(() => fired++, 0);');
      await idle();
      expect(value(dom, 'fired'), '0');
      dom.runtime.backgroundTick(const Duration(seconds: 1));
      expect(value(dom, 'fired'), '1');
    });

    test('still runs messages and setImmediate between frames', () async {
      final dom = hiddenPage();
      dom.run('''
        var got = [];
        var channel = new MessageChannel();
        channel.port1.onmessage = (event) => got.push(event.data);
        channel.port2.postMessage('one');
        setImmediate(() => got.push('two'));
      ''');
      await idle();
      expect(value(dom, 'got.join(",")'), "'one,two'");
    });

    test('runs no animation frames until it is shown and ticked', () {
      final dom = hiddenPage();
      dom.run('var frames = 0; requestAnimationFrame(() => frames++);');
      dom.runtime
        ..backgroundTick(const Duration(seconds: 1))
        ..backgroundTick(const Duration(seconds: 2));
      expect(value(dom, 'frames'), '0');
      dom.runtime.setVisible(visible: true);
      dom.advance(16);
      expect(value(dom, 'frames'), '1');
    });

    test('keeps its clock going on the background clock and back', () {
      final dom = DomHarness('<p></p>');
      dom.advance(1000);
      dom.run('var fired = false; setTimeout(() => fired = true, 1500);');
      dom.runtime.setVisible(visible: false);
      // The host's background clock starts from its own zero.
      dom.runtime.backgroundTick(const Duration(seconds: 1));
      dom.runtime.backgroundTick(const Duration(seconds: 2));
      expect(value(dom, 'fired'), 'false');
      dom.runtime.backgroundTick(const Duration(seconds: 3));
      expect(value(dom, 'fired'), 'true');
      // A new view ticks from its own zero; the clock carries on from
      // where it was instead of waiting for the view to catch up.
      dom.runtime.setVisible(visible: true);
      dom.now = 0;
      dom.advance(16);
      dom.run('var later = false; setTimeout(() => later = true, 10);');
      dom.advance(20);
      expect(value(dom, 'later'), 'true');
    });

    test('a frozen page runs nothing at background ticks', () {
      final dom = hiddenPage();
      dom.run('var fired = 0; setInterval(() => fired++, 10);');
      dom.runtime
        ..freeze()
        ..backgroundTick(const Duration(seconds: 5));
      expect(value(dom, 'fired'), '0');
    });
  });
}
