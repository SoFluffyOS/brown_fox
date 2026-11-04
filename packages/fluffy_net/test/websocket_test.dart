import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:test/test.dart';

Future<void> settle(DomHarness dom, [int rounds = 6]) async {
  for (var round = 0; round < rounds; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

DomHarness page({String html = '<html><body></body></html>'}) => DomHarness(
  html,
  baseUrl: 'https://site.test/app/',
  extensions: const [NetExtension()],
);

WebSocketApi socketsOf(DomHarness dom) =>
    dom.runtime.extension<WebSocketApi>() ?? fail('no WebSocket');

final class FakeSocket implements HostSocket {
  final List<Object> sent = [];
  void Function(Object data)? onMessage;
  void Function(int? code, String? reason)? onClose;
  var closedByScript = false;

  @override
  String get protocol => 'chat';

  @override
  void listen({
    required void Function(Object data) onMessage,
    required void Function(int? code, String? reason) onClose,
    required void Function() onError,
  }) {
    this.onMessage = onMessage;
    this.onClose = onClose;
  }

  @override
  void send(Object data) => sent.add(data);

  @override
  void close([int? code, String? reason]) {
    closedByScript = true;
    onClose?.call(code ?? 1000, reason);
  }
}

void main() {
  group('WebSocket', () {
    test('connects through the host and exchanges messages', () async {
      final fake = FakeSocket();
      final dom = page();
      socketsOf(dom).connector = (url, protocols) async {
        expect(url, 'wss://echo.test/socket');
        expect(protocols, ['chat']);
        return fake;
      };
      dom.run('''
        globalThis.log = [];
        const ws = new WebSocket('wss://echo.test/socket', 'chat');
        globalThis.ws = ws;
        ws.binaryType = 'arraybuffer';
        ws.onopen = () => { log.push('open:' + ws.readyState + ':' + ws.protocol); ws.send('hello'); ws.send(new Uint8Array([1, 2])); };
        ws.onmessage = e => log.push(typeof e.data === 'string' ? 'text:' + e.data : 'bin:' + e.data.byteLength);
        ws.onclose = e => log.push('close:' + e.code + ':' + e.wasClean + ':' + e.reason);
        log.push('state:' + ws.readyState);
      ''');
      await settle(dom);
      expect(fake.sent.first, 'hello');
      expect(fake.sent.last, isA<Uint8List>());
      fake.onMessage?.call('from server');
      fake.onMessage?.call(Uint8List.fromList([9, 9, 9]));
      await settle(dom);
      dom.run("ws.close(1000, 'bye');");
      await settle(dom);
      expect(
        dom.show("result = log.join('|')"),
        "'state:0|open:1:chat|text:from server|bin:3|close:1000:true:bye'",
      );
      expect(fake.closedByScript, isTrue);
    });

    test('without a connector the connection fails', () async {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const ws = new WebSocket('ws://nowhere.test/');
        ws.onerror = () => log.push('error');
        ws.onclose = e => log.push('close:' + e.code + ':' + ws.readyState);
        try { ws.send('x') } catch (e) { log.push(e.name) }
      ''');
      await settle(dom);
      expect(
        dom.show('result = log.join()'),
        "'InvalidStateError,error,close:1006:3'",
      );
    });

    test('bad URLs throw SyntaxError', () {
      final dom = page();
      expect(
        dom.show(
          "try { new WebSocket('ftp://x.test') } catch (e) { result = e.name }",
        ),
        "'SyntaxError'",
      );
    });
  });

  test('an open socket keeps a page out of the cache until it closes', () {
    final harness = page();
    final never = Completer<HostSocket>();
    socketsOf(harness).connector = (url, protocols) => never.future;
    harness.load().run('var socket = new WebSocket("wss://example.com/");');
    expect(harness.runtime.blocksPageCache, isTrue);
    harness.run('socket.close();');
    expect(harness.runtime.blocksPageCache, isFalse);
  });

  test('without the extension WebSocket and EventSource are absent', () {
    final dom = DomHarness(
      '<p id="out"></p><script>'
      "document.getElementById('out').textContent = ["
      "typeof WebSocket, 'WebSocket' in window, typeof EventSource, typeof CloseEvent,"
      "typeof WebSocket === 'undefined' ? 'polling' : 'socket'].join();"
      '</script>',
    ).load();
    expect(
      dom.arena.textContent(dom.byId('out')),
      'undefined,false,undefined,undefined,polling',
    );
  });
}
