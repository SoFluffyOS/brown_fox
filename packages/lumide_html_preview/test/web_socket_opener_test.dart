import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/index.html';

void main() {
  test("a page's WebSocket opens through the host's opener", () async {
    final asked = <(Uri, List<String>)>[];
    final host = RecordingNavigationHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _EmptyFetcher(),
      extensions: const [NetExtension()],
      openWebSocket: (url, protocols) {
        asked.add((url, protocols));
        return Future.error(const SocketException('refused'));
      },
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<html><body><p id="out"></p><script>'
      'const socket = new WebSocket("wss://ws.example/chat?room=1",'
      ' ["a", "b"]);'
      'socket.onerror = () => {'
      ' document.getElementById("out").textContent = "failed"; };'
      '</script></body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    for (var turn = 0; turn < 5; turn++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      preview.document.pump(400, 300);
    }
    expect(
      [for (final (url, protocols) in asked) '$url ${protocols.join(',')}'],
      ['wss://ws.example/chat?room=1 a,b'],
    );
    final arena = preview.document.arena;
    expect(arena.textContent(preview.document.byId('out')), 'failed');
  });
}

final class _EmptyFetcher implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => RemoteResponse(
    status: 404,
    bytes: Uint8List(0),
    url: url.toString(),
  );
}
