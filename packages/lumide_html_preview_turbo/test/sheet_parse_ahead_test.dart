import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _page = 'https://site.example/index.html';

/// Answers each request when the test releases it.
final class _GatedFetcher implements RemoteFetcher {
  _GatedFetcher(this.files);

  final Map<String, String> files;
  final Map<String, Completer<void>> _gates = {};

  Completer<void> _gate(String url) => _gates.putIfAbsent(url, Completer.new);

  void release(String url) {
    final gate = _gate(url);
    if (!gate.isCompleted) gate.complete();
  }

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    await _gate(address).future;
    final text = files[address];
    if (text == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(text)),
      url: address,
    );
  }
}

Future<void> _tick() => Future<void>.delayed(const Duration(milliseconds: 20));

/// Waits, a bounded number of turns, until [done] holds.
Future<void> _until(bool Function() done) async {
  for (var turn = 0; turn < 400 && !done(); turn++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('a large sheet that arrives before the first paint is parsed off '
      'the main isolate and adopted when the page is styled', () async {
    final unique = DateTime.now().microsecondsSinceEpoch;
    final large = [
      '.box { padding-left: 7px }',
      for (var rule = 0; rule < 2000; rule++)
        '.k$unique-$rule { color: red; margin: ${rule % 9}px }',
    ].join('\n');
    expect(SheetParseWorker.shouldParse(large.length), isTrue);
    final fetcher = _GatedFetcher({
      'https://site.example/large.css': large,
      'https://site.example/small.css': '.box { padding-top: 3px }',
    });
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      loader: TurboPageLoader(),
    );
    addTearDown(session.dispose);
    session.reload(
      '<html><head><link rel="stylesheet" href="/large.css">'
      '<link rel="stylesheet" href="/small.css"></head>'
      '<body><div class="box" id="box">x</div></body></html>',
    );
    final cache = SheetCache.shared;
    fetcher.release('https://site.example/large.css');
    await _until(() => cache.holds(large));
    expect(cache.holds(large), isTrue);
    final misses = cache.misses;
    fetcher.release('https://site.example/small.css');
    await _until(() => session.document.byId('box') >= 0);
    await _tick();
    final document = session.document;
    document.pump(800, 600);
    final style = document.styles.styleOf(document.byId('box'));
    expect(style.pxOf(Prop.paddingLeft), 7);
    expect(style.pxOf(Prop.paddingTop), 3);
    // Only the small sheet was parsed here.
    expect(cache.misses - misses, 1);
  });

  test('a large sheet the first paint waits on alone is parsed where the '
      'page is styled', () async {
    final unique = DateTime.now().microsecondsSinceEpoch;
    final large = [
      '.box { padding-left: 5px }',
      for (var rule = 0; rule < 2000; rule++)
        '.q$unique-$rule { color: blue; margin: ${rule % 9}px }',
    ].join('\n');
    final fetcher = _GatedFetcher({
      'https://site.example/large.css': large,
      'https://site.example/small.css': '.box { padding-top: 2px }',
    });
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      loader: TurboPageLoader(),
    );
    addTearDown(session.dispose);
    session.reload(
      '<html><head><link rel="stylesheet" href="/large.css">'
      '<link rel="stylesheet" href="/small.css"></head>'
      '<body><div class="box" id="box">x</div></body></html>',
    );
    fetcher.release('https://site.example/small.css');
    await _tick();
    final cache = SheetCache.shared;
    final misses = cache.misses;
    fetcher.release('https://site.example/large.css');
    await _until(() => session.document.byId('box') >= 0);
    await _tick();
    final document = session.document;
    document.pump(800, 600);
    final style = document.styles.styleOf(document.byId('box'));
    expect(style.pxOf(Prop.paddingLeft), 5);
    expect(cache.misses - misses, greaterThanOrEqualTo(1));
  });
}
