import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_workers/fluffy_workers.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness(
  '<html><body></body></html>',
  baseUrl: 'https://site.test/app/',
  extensions: const [WorkersExtension()],
);

/// Lets the event loop run the tasks the runtime woke for.
Future<void> idle() async {
  for (var turn = 0; turn < 20; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String value(DomHarness dom, String expression) =>
    dom.show('result = $expression;');

/// A page whose tasks stop at every look at the clock, so each long run is
/// cut into many slices.
DomHarness slicedPage(String html) {
  final dom = DomHarness(html, extensions: const [WorkersExtension()]);
  dom.runtime
    ..runsTasksBetweenFrames = true
    ..taskSlice = Duration.zero;
  return dom;
}

/// Lets the event loop carry on with stopped tasks until the page has
/// stayed idle for a while.
Future<void> settle(DomHarness dom) async {
  var turns = 0;
  var idle = 0;
  while (turns < 20000 && idle < 20) {
    final waiting = dom.runtime.isBusy || dom.runtime.hasWaitingTasks;
    idle = switch (waiting) {
      true => 0,
      false => idle + 1,
    };
    await Future<void>.delayed(Duration.zero);
    turns++;
  }
}

String read(DomHarness dom, String expression) {
  dom.runtime.taskSlice = null;
  final shown = dom.show('result = $expression;');
  dom.runtime.taskSlice = Duration.zero;
  return shown;
}

void main() {
  group('channels', () {
    test('MessageChannel ports talk to each other', () {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const { port1, port2 } = new MessageChannel();
        port1.onmessage = e => log.push('1 got ' + e.data);
        port2.onmessage = e => { log.push('2 got ' + e.data); port2.postMessage('pong'); };
        port1.postMessage('ping');
      ''');
      dom.advance(10);
      dom.advance(10);
      expect(dom.show("result = log.join('|')"), "'2 got ping|1 got pong'");
    });

    test('BroadcastChannel reaches other channels of the same name only', () {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const a = new BroadcastChannel('x'), b = new BroadcastChannel('x'), c = new BroadcastChannel('y');
        a.onmessage = () => log.push('a'); b.onmessage = e => log.push('b:' + e.data); c.onmessage = () => log.push('c');
        a.postMessage('hello');
      ''');
      dom.advance(10);
      expect(dom.show('result = log.join()'), "'b:hello'");
    });

    test('ports and channels have empty handler properties', () {
      final dom = page();
      expect(dom.show('result = new MessageChannel().port1.onmessage'), 'null');
      expect(
        dom.show('result = new BroadcastChannel("c").onmessage'),
        'null',
      );
    });

    test("a channel's messages run between frames, and while hidden", () async {
      final dom = page();
      dom.runtime.runsTasksBetweenFrames = true;
      dom.advance(1000);
      dom.runtime.setVisible(visible: false);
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

    test('a message listener is sliced, and the next listener and later '
        'messages wait for it', () async {
      final dom = slicedPage('<p></p>');
      dom.runtime.runScript('''
        var log = [];
        const channel = new MessageChannel();
        channel.port1.onmessage = (event) => {
          let n = 0;
          for (let i = 0; i < 30000; i++) n += i;
          log.push('first ' + event.data + ' ' + n);
          Promise.resolve().then(() => log.push('micro ' + event.data));
        };
        channel.port1.addEventListener('message', (event) => {
          log.push('second ' + event.data + ' ' +
            (event.currentTarget === channel.port1));
        });
        channel.port2.postMessage('a');
        channel.port2.postMessage('b');
      ''');
      final stops = dom.vm.suspensions;
      await settle(dom);
      expect(dom.vm.suspensions - stops, greaterThan(5));
      expect(
        read(dom, 'log.join()'),
        "'first a 449985000,second a true,micro a,"
        "first b 449985000,second b true,micro b'",
      );
    });
  });

  test('without the extension the channels and Worker are absent', () {
    final dom = DomHarness(
      '<p id="out"></p><script>'
      "var schedule = typeof MessageChannel !== 'undefined' ? 'channel' "
      ": 'timeout';"
      "document.getElementById('out').textContent = ["
      'typeof Worker, typeof MessageChannel, typeof MessagePort,'
      'typeof BroadcastChannel, typeof postMessage, schedule].join();'
      '</script>',
    ).load();
    expect(
      dom.arena.textContent(dom.byId('out')),
      'undefined,undefined,undefined,undefined,function,timeout',
    );
  });
}
