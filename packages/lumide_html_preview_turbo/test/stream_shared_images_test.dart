import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _page = 'https://site.example/index.html';
const _logo = 'https://site.example/logo.png';

final class _Fetcher implements RemoteFetcher {
  final List<String> requested = [];

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    requested.add(address);
    return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
  }
}

Future<ui.Image> _decoded(int width, int height) async {
  final rgba = Uint8List(width * height * 4);
  for (var index = 0; index < rgba.length; index += 4) {
    rgba[index + 3] = 255;
  }
  final codec = await ui.instantiateImageCodec(
    encodePng(rgba, width, height),
  );
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

String _filler(int count) => [
  for (var index = 0; index < count; index++)
    '<p class="f">paragraph $index with some words in it</p>',
].join();

void main() {
  testWidgets('a picture another page decoded is not fetched again when the '
      'page streams through the parse worker', (tester) async {
    final worker = await tester.runAsync(HtmlParseWorker.spawn);
    final shared = SharedImages();
    final logo = await tester.runAsync(() => _decoded(8, 8));
    if (worker == null || logo == null) fail('the worker did not start');
    shared.put(_logo, logo, const ui.Size(8, 8));
    logo.dispose();
    final fetcher = _Fetcher();
    final milestones = <LoadMilestone>[];
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      sharedImages: shared,
      loader: TurboPageLoader(
        parseWorker: worker,
        onLoadTrace: (milestone, _) => milestones.add(milestone),
      ),
    );
    final body = StreamController<List<int>>();
    // Its timers run on the real clock, as the page's network does.
    await tester.runAsync(
      () async => session.reloadStream(
        body.stream,
        decoder: Utf8ChunkDecoder.new,
        decodeWhole: (bytes) => utf8.decode(bytes, allowMalformed: true),
        entryPath: _page,
        resetScroll: true,
      ),
    );
    // The body so far goes to the worker in one piece once the session
    // stops waiting for its end, so its pictures are in the piece the
    // worker sends back before the page is staged.
    body.add(
      utf8.encode(
        '<!doctype html><body><img id="logo" src="/logo.png">'
        '${_filler(3000)}',
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(TurboPageLoader.streamAfter * 3),
    );
    expect(worker.requests, 1);
    body.add(utf8.encode('</body>'));
    await tester.runAsync(body.close);
    for (var step = 0; step < 200; step++) {
      if (milestones.contains(LoadMilestone.settled)) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(milestones, contains(LoadMilestone.settled));
    expect(session.document.byId('logo'), isNot(DocumentArena.noNode));
    expect(fetcher.requested, isNot(contains(_logo)));
    session.dispose();
    worker.close();
    shared.clear();
  });
}
