import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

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

/// Sheets that arrive after a page is shown, and `<link>`s a script adds
/// for files still on their way, as a page with lazily loaded styles does
/// while it loads. Each makes the page read its sheets again; what that
/// costs is counted here, not timed: the main isolate is held for as long
/// as this work takes, and it was what froze scrolling on such pages.
void main() {
  late _GatedFetcher fetcher;
  late PreviewSession session;
  final rows = [
    for (var index = 0; index < 400; index++)
      '<div class="row r${index % 7}"><span>row $index</span></div>',
  ].join();
  final sheets = {
    for (var index = 0; index < 6; index++)
      'https://site.example/late$index.css':
          '.r$index { padding: ${index + 1}px } '
          '${[for (var rule = 0; rule < 200; rule++) '.x$index-$rule { color: red }'].join(' ')}',
  };

  PreviewSession open() {
    fetcher = _GatedFetcher({
      'https://site.example/base.css': '.row { margin: 1px }',
      ...sheets,
    });
    return PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
    );
  }

  tearDown(() => session.dispose());

  test('links for files not yet in restyle nothing, and each sheet that '
      'arrives is parsed once while the others are only read again', () async {
    session = open()
      ..reload(
        '<html><head><link rel="stylesheet" href="/base.css"></head>'
        '<body>$rows<script>'
        'for (var i = 0; i < 6; i++) {'
        '  var link = document.createElement("link");'
        '  link.rel = "stylesheet"; link.href = "/late" + i + ".css";'
        '  document.head.appendChild(link);'
        '}</script></body></html>',
      );
    fetcher.release('https://site.example/base.css');
    await _tick();
    final document = session.document;
    document.pump(800, 600);
    final stats = document.styles.stats;
    final styledAtShow = stats.nodesStyled;
    // The script's links named files that had not arrived: reading the
    // sheets again found the ones there were.
    expect(styledAtShow, lessThan(1000));
    final cache = SheetCache.shared;
    final hitsBefore = document.sheetTextHits;
    for (var index = 0; index < 6; index++) {
      final misses = cache.misses;
      final styled = stats.nodesStyled;
      fetcher.release('https://site.example/late$index.css');
      await _tick();
      document.pump(800, 600);
      expect(cache.misses - misses, 1, reason: 'late$index parsed once');
      // The rows its rules name, not the page.
      expect(stats.nodesStyled - styled, lessThan(300), reason: '$index');
    }
    // The sheets already in were read again from the text made before.
    expect(document.sheetTextHits - hitsBefore, greaterThanOrEqualTo(6));
    final styled = stats.nodesStyled;
    session.runtime?.runScript(
      'var l = document.createElement("link"); l.rel = "stylesheet";'
      'l.href = "/never.css"; document.head.appendChild(l);',
      name: 'never',
    );
    await _tick();
    document.pump(800, 600);
    // The new <link> itself, not the page.
    expect(
      stats.nodesStyled - styled,
      lessThan(20),
      reason: 'a link with no file yet',
    );
  });
}
