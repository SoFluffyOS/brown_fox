import 'dart:async';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _listeners = '''
  <script>
    for (const type of ['pageshow', 'pagehide']) {
      addEventListener(type, (event) => console.log(
        type, event.persisted, event instanceof PageTransitionEvent,
        document.visibilityState));
    }
    document.addEventListener('visibilitychange',
      () => console.log('visibility', document.visibilityState, document.hidden));
  </script>''';

DomHarness page(String body) =>
    DomHarness('<html><body>$body</body></html>').load();

void main() {
  group('page lifecycle', () {
    test('a loaded page hears pageshow, not persisted', () {
      final harness = page(_listeners);
      expect(harness.logs, ['pageshow false true visible']);
    });

    test('freezing hides the page and thawing shows it again', () {
      final harness = page(_listeners)..logs.clear();
      harness.runtime.freeze();
      expect(harness.runtime.isFrozen, isTrue);
      expect(harness.logs, [
        'visibility hidden true',
        'pagehide true true hidden',
      ]);
      harness
        ..logs.clear()
        ..runtime.thaw();
      expect(harness.logs, [
        'visibility visible false',
        'pageshow true true visible',
      ]);
    });

    test('timers wait while frozen and time frozen does not count', () {
      final harness = page(
        '<script>setTimeout(() => console.log("fired"), 100);</script>',
      )..advance(50);
      harness.runtime.freeze();
      expect(harness.runtime.needsFrame, isFalse);
      harness.advance(1000);
      expect(harness.logs, isEmpty);
      harness.runtime.thaw();
      // The first frame after thawing starts the clock again.
      harness
        ..advance(16)
        ..advance(40);
      expect(harness.logs, isEmpty);
      harness.advance(20);
      expect(harness.logs, ['fired']);
    });

    test('a fetch that answers while frozen is delivered on thaw', () async {
      final harness = DomHarness('<html><body></body></html>');
      final answer = Completer<FetchResponse>();
      harness.runtime.window.fetchHandler = (url, method, body, headers) =>
          answer.future;
      harness.load().run(
        'fetch("/data").then(r => r.text()).then(t => console.log("got " + t));',
      );
      harness.runtime.freeze();
      answer.complete(
        const FetchResponse(
          status: 200,
          statusText: 'OK',
          body: 'late',
          url: '/data',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      harness.vm.runMicrotasks();
      expect(harness.logs, isEmpty);
      harness.runtime.thaw();
      await Future<void>.delayed(Duration.zero);
      harness.vm.runMicrotasks();
      expect(harness.logs, ['got late']);
    });

    test('an unload listener keeps a page out of the cache', () {
      expect(page('<p>plain</p>').runtime.blocksPageCache, isFalse);
      expect(
        page(
          '<script>addEventListener("unload", () => {});</script>',
        ).runtime.blocksPageCache,
        isTrue,
      );
      expect(
        page(
          '<script>onunload = function () {};</script>',
        ).runtime.blocksPageCache,
        isTrue,
      );
      expect(
        DomHarness(
          '<html><body onunload="x()"></body></html>',
        ).load().runtime.blocksPageCache,
        isTrue,
      );
      expect(
        page(
          '<script>addEventListener("pagehide", () => {});</script>',
        ).runtime.blocksPageCache,
        isFalse,
      );
    });

    test('an open socket keeps a page out of the cache until it closes', () {
      final harness = DomHarness('<html><body></body></html>');
      final never = Completer<HostSocket>();
      harness.runtime.window.socketConnector = (url, protocols) => never.future;
      harness.load().run('var socket = new WebSocket("wss://example.com/");');
      expect(harness.runtime.blocksPageCache, isTrue);
      harness.run('socket.close();');
      expect(harness.runtime.blocksPageCache, isFalse);
    });

    test('a hidden tab reports it and hears visibilitychange once', () {
      final harness = page(_listeners)..logs.clear();
      harness.runtime
        ..setVisible(visible: false)
        ..setVisible(visible: false);
      expect(harness.logs, ['visibility hidden true']);
      harness.runtime.setVisible(visible: true);
      expect(harness.logs.last, 'visibility visible false');
    });
  });
}
