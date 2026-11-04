import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';

Uint8List _png(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var index = 0; index < rgba.length; index += 4) {
    rgba[index + 2] = 255;
    rgba[index + 3] = 255;
  }
  return encodePng(rgba, width, height);
}

final class _Fetcher implements RemoteFetcher {
  _Fetcher(this.files);

  final Map<String, Uint8List> files;
  final List<String> requested = [];
  final Map<String, Completer<void>> gates = {};

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    requested.add(address);
    final gate = gates[address];
    if (gate != null) await gate.future;
    final bytes = files[address];
    return RemoteResponse(
      status: bytes == null ? 404 : 200,
      bytes: bytes ?? Uint8List(0),
      url: address,
    );
  }
}

Future<void> _wait(WidgetTester tester, [int milliseconds = 150]) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: milliseconds)),
  );
}

PreviewSession _session(_Fetcher fetcher, String html) => PreviewSession(
  sources: FileSystemSources(),
  host: RecordingPreviewHost(),
  entryPath: 'https://site.example/page/',
  fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  remote: fetcher,
  sharedImages: SharedImages(),
)..reload(html);

void main() {
  group('an <image> in an inline svg', () {
    testWidgets('loads its href against the page and paints its svg again, '
        'without layout, when it arrives', (tester) async {
      final fetcher = _Fetcher({
        'https://site.example/page/a.png': _png(4, 4),
      });
      final gate = fetcher.gates['https://site.example/page/a.png'] =
          Completer();
      final session = _session(
        fetcher,
        '<svg id="s" width="40" height="40"><image width="40" height="40" '
        'href="a.png"/></svg>',
      );
      addTearDown(session.dispose);
      final document = session.document..pump(400, 300);
      await tester.runAsync(
        () => renderPixels(document, width: 50, height: 50),
      );
      await _wait(tester);
      expect(fetcher.requested, contains('https://site.example/page/a.png'));
      document.pump(400, 300);
      gate.complete();
      await _wait(tester);
      expect(document.arena.pipelineDirtyMask & DirtyFlags.layout, 0);
      expect(document.arena.pipelineDirtyMask & DirtyFlags.paint, isNot(0));
      document.pump(400, 300);
      final px = await tester.runAsync(
        () => renderPixels(document, width: 50, height: 50),
      );
      if (px == null) fail('not drawn');
      final svg = document.byId('s');
      final x = document.layout.x(svg).round() + 20;
      final y = document.layout.y(svg).round() + 20;
      expect(px.at(x, y), 0xFF0000FF);
    });

    testWidgets('holds the window load event until it has loaded', (
      tester,
    ) async {
      final fetcher = _Fetcher({
        'https://site.example/page/a.png': _png(4, 4),
      });
      final gate = fetcher.gates['https://site.example/page/a.png'] =
          Completer();
      final session = _session(
        fetcher,
        '<svg width="40" height="40"><image width="40" height="40" '
        'href="a.png"/></svg>'
        '<p id="out">waiting</p>'
        '<script>addEventListener("load", () => '
        'document.getElementById("out").dataset.loaded = "yes")</script>',
      );
      addTearDown(session.dispose);
      final document = session.document..pump(400, 300);
      await _wait(tester);
      final out = document.byId('out');
      final loaded = document.arena.atoms.intern('data-loaded');
      expect(document.arena.attribute(out, loaded), isNull);
      gate.complete();
      await _wait(tester, 300);
      expect(document.arena.attribute(out, loaded), 'yes');
    });

    testWidgets('fires load when a script sets its href', (tester) async {
      final fetcher = _Fetcher({
        'https://site.example/page/b.png': _png(4, 4),
      });
      final session = _session(
        fetcher,
        '<svg width="40" height="40"><image id="i" width="40" height="40"/>'
        '</svg><p id="out"></p>'
        '<script>const i = document.getElementById("i");'
        'i.addEventListener("load", () => '
        'document.getElementById("out").dataset.state = "load");'
        'i.addEventListener("error", () => '
        'document.getElementById("out").dataset.state = "error");'
        'i.setAttribute("href", "b.png");</script>',
      );
      addTearDown(session.dispose);
      session.document.pump(400, 300);
      await _wait(tester, 300);
      final document = session.document;
      final state = document.arena.atoms.intern('data-state');
      expect(document.arena.attribute(document.byId('out'), state), 'load');
    });
  });
}
