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

DomHarness page({bool between = true}) {
  final dom = DomHarness('<p></p>');
  dom.runtime.runsTasksBetweenFrames = between;
  return dom;
}

void main() {
  group('tasks between frames', () {
    test('a chain of zero delays runs without waiting for a frame', () async {
      final dom = page();
      dom.run('''
        var steps = [];
        setTimeout(() => {
          steps.push('a');
          setTimeout(() => {
            steps.push('b');
            setImmediate(() => steps.push('c'));
          }, 0);
        }, 0);
      ''');
      expect(value(dom, 'steps.join("")'), "''");
      await idle();
      expect(value(dom, 'steps.join("")'), "'abc'");
    });

    test('messages and their channel run between frames', () async {
      final dom = page();
      dom.run('''
        var got = [];
        var channel = new MessageChannel();
        channel.port1.onmessage = (event) => got.push(event.data);
        channel.port2.postMessage('one');
        channel.port2.postMessage('two');
      ''');
      await idle();
      expect(value(dom, 'got.join(",")'), "'one,two'");
    });

    test('a timer with a delay still waits for the clock', () async {
      final dom = page();
      dom.run('var fired = false; setTimeout(() => fired = true, 10);');
      await idle();
      expect(value(dom, 'fired'), 'false');
      dom.advance(20);
      expect(value(dom, 'fired'), 'true');
    });

    test(
      'a deeply nested zero delay is clamped and waits for a frame',
      () async {
        final dom = page();
        dom.run('''
        var depth = 0;
        function next() { depth++; if (depth < 20) setTimeout(next, 0); }
        setTimeout(next, 0);
      ''');
        await idle();
        expect(value(dom, 'depth'), '5');
        dom.advance(5);
        expect(value(dom, 'depth'), '6');
      },
    );

    test('at most a bounded number of wakes run between two frames', () async {
      final dom = page();
      dom.run('''
        var count = 0;
        function next() { count++; if (count < 3000) setImmediate(next); }
        setImmediate(next);
      ''');
      for (var turn = 0; turn < 3; turn++) {
        await idle();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(value(dom, 'count'), '1000');
      dom.advance(1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(value(dom, 'count'), '2001');
    });

    test('off, every task waits for the next frame', () async {
      final dom = page(between: false);
      dom.run('var fired = false; setTimeout(() => fired = true, 0);');
      await idle();
      expect(value(dom, 'fired'), 'false');
      dom.advance(1);
      expect(value(dom, 'fired'), 'true');
    });
  });
}
