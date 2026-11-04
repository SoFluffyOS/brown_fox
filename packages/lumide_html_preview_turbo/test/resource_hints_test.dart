import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _pageUrl = 'https://site.example/docs/index.html';

void main() {
  late RecordingPreviewHost host;
  late _Fetcher fetcher;
  late _Hints hints;

  setUp(() {
    host = RecordingPreviewHost();
    fetcher = _Fetcher();
    hints = _Hints();
  });

  PreviewSession open(String html, {bool withHints = true}) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      loader: TurboPageLoader(
        hints: switch (withHints) {
          true => hints,
          false => null,
        },
      ),
    )..reload(html);
    preview.document.pump(400, 300);
    return preview;
  }

  Future<void> settle(PreviewSession preview) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    preview.document.pump(400, 300);
  }

  group('requests say what they are for', () {
    test('stylesheet, script, image and font carry Sec-Fetch-Dest', () async {
      final preview = open(
        '<html><head><link rel="stylesheet" href="/a.css">'
        '<style>@font-face { font-family: F; src: url(/f.woff2) }'
        'p { font-family: F }</style></head>'
        '<body><p>text</p><img src="/i.png"><script src="/s.js"></script>'
        '</body></html>',
      );
      addTearDown(preview.dispose);
      await settle(preview);
      expect(fetcher.destinationOf('https://site.example/a.css'), 'style');
      expect(fetcher.destinationOf('https://site.example/s.js'), 'script');
      expect(fetcher.destinationOf('https://site.example/i.png'), 'image');
      expect(fetcher.destinationOf('https://site.example/f.woff2'), 'font');
    });

    test('fetch() is a cors request for an empty destination', () async {
      final preview = open(
        '<html><body><script>fetch("/api").then(r => r.text());'
        '</script></body></html>',
      );
      addTearDown(preview.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final headers = fetcher.headersOf('https://site.example/api');
      expect(headers['Sec-Fetch-Dest'], 'empty');
      expect(headers['Sec-Fetch-Mode'], 'cors');
    });

    test('a script cannot choose its own Sec-Fetch headers', () async {
      final preview = open(
        '<html><body><script>fetch("/api", {headers: '
        '{"Sec-Fetch-Dest": "document"}});</script></body></html>',
      );
      addTearDown(preview.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        fetcher.headersOf('https://site.example/api')['Sec-Fetch-Dest'],
        'empty',
      );
    });
  });

  group('hints', () {
    test('the head of a web page announces its link hints', () async {
      final preview = open(
        '<html><head>'
        '<link rel="preconnect" href="https://cdn.example">'
        '<link rel="dns-prefetch" href="//ads.example">'
        "<link rel='preload' href='/font.woff2' as='font' crossorigin>"
        '<link rel="modulepreload" href="/app.mjs">'
        '<link rel="prefetch" href="/next.html">'
        '<link rel="stylesheet" href="/a.css">'
        '<link rel="icon" href="/i.ico">'
        '</head><body><link rel="preconnect" href="https://late.example">'
        '</body></html>',
      );
      addTearDown(preview.dispose);
      expect(hints.log, [
        'preconnect https://cdn.example',
        'dnsPrefetch https://ads.example',
        'preload https://site.example/font.woff2 font',
        'preload https://site.example/app.mjs script',
        'prefetch https://site.example/next.html',
      ]);
    });

    test('they go out once per page, not once per reload', () async {
      final preview = open(
        '<html><head><link rel="preconnect" href="https://cdn.example">'
        '<link rel="stylesheet" href="/slow.css"></head><body></body></html>',
      );
      addTearDown(preview.dispose);
      await settle(preview);
      expect(
        hints.log.where((line) => line.startsWith('preconnect')),
        hasLength(1),
      );
    });

    test('a page without a hint receiver loads as before', () async {
      final preview = open(
        '<html><head><link rel="preconnect" href="https://cdn.example">'
        '</head><body></body></html>',
        withHints: false,
      );
      addTearDown(preview.dispose);
      expect(hints.log, isEmpty);
    });

    test('a link under the pointer is reported with its address', () async {
      final preview = open(
        '<html><body><a id="l" href="/docs/next.html" '
        'style="display:block;width:100px;height:20px">next</a>'
        '<a id="m" href="https://other.example/x" '
        'style="display:block;width:100px;height:20px">other</a>'
        '</body></html>',
      );
      addTearDown(preview.dispose);
      final interaction = InteractionController(preview.document);
      preview.attachInteraction(interaction);
      interaction.pointerMove(10, 10, 0);
      interaction.pointerMove(12, 12, 0);
      interaction.pointerMove(10, 30, 0);
      expect(hints.log, [
        'hover https://site.example/docs/next.html',
        'hover https://other.example/x',
      ]);
    });
  });
}

final class _Hints implements ResourceHints {
  final List<String> log = [];

  @override
  void hint(
    Uri page,
    Uri target,
    ResourceHintKind kind, {
    String destination = 'empty',
  }) {
    final suffix = switch (kind) {
      ResourceHintKind.preload => ' $destination',
      _ => '',
    };
    log.add('${kind.name} $target$suffix');
  }

  @override
  void linkHovered(Uri page, Uri target) => log.add('hover $target');
}

final class _Fetcher implements RemoteFetcher {
  final Map<String, Map<String, String>> _headers = {};

  String? destinationOf(String url) => _headers[url]?['Sec-Fetch-Dest'];

  Map<String, String> headersOf(String url) => _headers[url] ?? const {};

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    _headers[url.toString()] = headers;
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode('')),
      url: url.toString(),
    );
  }
}
