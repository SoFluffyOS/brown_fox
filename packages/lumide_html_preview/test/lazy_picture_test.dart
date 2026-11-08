import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

final class _Fetcher implements RemoteFetcher {
  final List<String> requested = [];

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    requested.add(url.toString());
    return RemoteResponse(status: 404, bytes: Uint8List(0), url: '$url');
  }
}

// A picture with loading="lazy" loads only once it stands within 1250px of
// the view, as Chrome loads it; until then it keeps the box its attributes
// give (headless Chrome, a 300x100 picture with alt text that does not
// load: 96x18 of alt text up to 2000px down a 800px view, 300x100 from
// 2500px; stripe.com's customer pictures, lazy and 2460x1060, stood as
// their alt text and left the page 4300px short).
void main() {
  testWidgets('a lazy picture far from the view waits to load', (
    tester,
  ) async {
    final fetcher = _Fetcher();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: 'https://site.example/',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      sharedImages: SharedImages(),
    );
    addTearDown(session.dispose);
    session.reload(
      '<!DOCTYPE html><body style="margin:0">'
      '<img id="near" loading="lazy" width="300" height="100" alt="Alt text"'
      ' src="near.png"><div style="height:3000px"></div>'
      '<img id="far" loading="lazy" width="300" height="100" alt="Alt text"'
      ' src="far.png"></body>',
    );
    final document = session.document..pump(800, 800);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    document.pump(800, 800);
    expect(fetcher.requested, ['https://site.example/near.png']);
    final far = document.byId('far');
    expect(document.layout.width(far), 300);
    expect(document.layout.height(far), 100);
    expect(document.layout.width(document.byId('near')), lessThan(300));
    document.pump(800, 800, visibleBottom: 3000);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    expect(fetcher.requested, contains('https://site.example/far.png'));
  });

  // An SVG picture waits for the view as any other: it was asked for its
  // size the moment layout reached it (ghpricing's lazy testimonial logos,
  // 2600px down, failed to load and showed their alt text where Chrome had
  // not asked for them yet).
  testWidgets('a lazy SVG picture far from the view waits to load', (
    tester,
  ) async {
    final fetcher = _Fetcher();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: 'https://site.example/',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      sharedImages: SharedImages(),
    );
    addTearDown(session.dispose);
    session.reload(
      '<!DOCTYPE html><body style="margin:0"><div style="height:3000px">'
      '</div><img id="far" loading="lazy" height="60" alt="Alt text"'
      ' src="far.svg"></body>',
    );
    final document = session.document..pump(800, 800);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    document.pump(800, 800);
    expect(fetcher.requested, isNot(contains('https://site.example/far.svg')));
  });

  // Chrome loads a lazy picture at once when another picture is loading
  // its address already: it is in the memory cache.
  testWidgets('a lazy picture far from the view whose address another '
      'picture loads loads with it', (tester) async {
    final fetcher = _Fetcher();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: 'https://site.example/',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      sharedImages: SharedImages(),
    );
    addTearDown(session.dispose);
    session.reload(
      '<!DOCTYPE html><body style="margin:0">'
      '<img id="near" width="300" height="100" alt="Alt text"'
      ' src="shared.png"><div style="height:3000px"></div>'
      '<img id="far" loading="lazy" width="300" height="100" alt="Alt text"'
      ' src="shared.png"></body>',
    );
    final document = session.document..pump(800, 800);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    document.pump(800, 800);
    expect(fetcher.requested, ['https://site.example/shared.png']);
    expect(document.layout.width(document.byId('near')), lessThan(300));
    expect(document.layout.width(document.byId('far')), lessThan(300));
  });
}
