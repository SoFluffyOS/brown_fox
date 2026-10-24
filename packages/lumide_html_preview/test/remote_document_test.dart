import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/docs/guide/index.html?x=1';

void main() {
  late RecordingPreviewHost host;
  late _RecordingFetcher fetcher;

  setUp(() {
    host = RecordingPreviewHost();
    fetcher = _RecordingFetcher({});
  });

  PreviewSession open(String html, Map<String, String> files) {
    fetcher = _RecordingFetcher(files);
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
    );
    preview.reload(html);
    preview.document.pump(400, 300);
    return preview;
  }

  Future<void> settle(PreviewSession preview) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    preview.document.pump(400, 300);
  }

  group('a web page resolves references against its address', () {
    test('stylesheets and scripts, relative and root-relative', () async {
      final preview = open(
        '<html><head><title>Guide</title>'
        '<link rel="stylesheet" href="/a.css">'
        '<link rel="stylesheet" href="local.css">'
        '<link rel="stylesheet" href="../up.css"></head>'
        '<body><p id="p">x</p><script src="app.js"></script></body></html>',
        {
          'https://site.example/a.css': '#p { width: 11px }',
          'https://site.example/docs/guide/local.css': '#p { height: 12px }',
          'https://site.example/docs/up.css': '#p { margin-left: 13px }',
          'https://site.example/docs/guide/app.js':
              'document.getElementById("p").textContent = "scripted";',
        },
      );
      addTearDown(preview.dispose);
      await settle(preview);
      final node = preview.document.byId('p');
      final style = preview.document.styles.styleOf(node);
      expect(style.pxOf(Prop.width), 11);
      expect(style.pxOf(Prop.height), 12);
      expect(style.pxOf(Prop.marginLeft), 13);
      expect(preview.document.arena.textContent(node), 'scripted');
      expect(preview.baseUrl, _pageUrl);
    });

    test('a protocol-relative reference keeps the page scheme', () async {
      final preview = open(
        '<html><head><link rel="stylesheet" href="//cdn.example/x.css">'
        '</head><body><p id="p"></p></body></html>',
        {'https://cdn.example/x.css': '#p { width: 21px }'},
      );
      addTearDown(preview.dispose);
      await settle(preview);
      final style = preview.document.styles.styleOf(preview.document.byId('p'));
      expect(style.pxOf(Prop.width), 21);
    });

    test('<base href> moves the base', () async {
      final preview = open(
        '<html><head><base href="/static/">'
        '<link rel="stylesheet" href="b.css"></head>'
        '<body><p id="p"></p></body></html>',
        {'https://site.example/static/b.css': '#p { width: 31px }'},
      );
      addTearDown(preview.dispose);
      await settle(preview);
      expect(preview.baseUrl, 'https://site.example/static/');
      final style = preview.document.styles.styleOf(preview.document.byId('p'));
      expect(style.pxOf(Prop.width), 31);
    });

    test('@import and url() inside a linked sheet follow the sheet', () async {
      final preview = open(
        '<html><head><link rel="stylesheet" href="css/main.css"></head>'
        '<body><p id="p"></p></body></html>',
        {
          'https://site.example/docs/guide/css/main.css':
              '@import "more.css"; #p { background: url(img/a.png) }',
          'https://site.example/docs/guide/css/more.css': '#p { width: 41px }',
        },
      );
      addTearDown(preview.dispose);
      await settle(preview);
      final style = preview.document.styles.styleOf(preview.document.byId('p'));
      expect(style.pxOf(Prop.width), 41);
      final atom = style.rawAtom(Prop.backgroundImage);
      expect(
        preview.document.arena.atoms.resolve(atom),
        contains('css/img/a.png'),
      );
    });

    test('images resolve against the page', () async {
      final preview = open(
        '<html><body><img src="pics/a.png"><img src="/b.png"></body></html>',
        {},
      );
      addTearDown(preview.dispose);
      await settle(preview);
      expect(
        fetcher.requested,
        contains('https://site.example/docs/guide/pics/a.png'),
      );
      expect(fetcher.requested, contains('https://site.example/b.png'));
    });

    test('fetch() with a relative address goes to the page host', () async {
      final preview = open(
        '<html><body><script>'
        'fetch("data.json?a=1").then(r => r.text())'
        '.then(t => console.log("got " + t));'
        '</script></body></html>',
        {'https://site.example/docs/guide/data.json?a=1': 'hello'},
      );
      addTearDown(preview.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      preview.runtime?.tick(const Duration(milliseconds: 16));
      expect(host.consoleLines, contains('got hello'));
    });

    test('a web page cannot read files on disk', () async {
      final secret = File('${Directory.systemTemp.path}/brown_fox_secret.txt')
        ..writeAsStringSync('#p { width: 99px }');
      addTearDown(secret.deleteSync);
      final preview = open(
        '<html><head><link rel="stylesheet" href="file://${secret.path}">'
        '</head><body><p id="p"></p><script>'
        'fetch("file://${secret.path}").then(r => r.text())'
        '.then(t => console.log("leak " + t), e => console.log("blocked"));'
        '</script></body></html>',
        {},
      );
      addTearDown(preview.dispose);
      await settle(preview);
      preview.runtime?.tick(const Duration(milliseconds: 16));
      final style = preview.document.styles.styleOf(preview.document.byId('p'));
      expect(style.pxOf(Prop.width), isNot(99));
      expect(host.consoleLines, isNot(contains(startsWith('leak'))));
    });

    test('a seeded file is not fetched again', () async {
      final fetched = _RecordingFetcher({});
      final preview =
          PreviewSession(
            sources: FileSystemSources(),
            host: host,
            entryPath: _pageUrl,
            remote: fetched,
          )..seedResource(
            'https://site.example/s.css',
            Uint8List.fromList(utf8.encode('#p { width: 51px }')),
          );
      addTearDown(preview.dispose);
      preview.reload(
        '<link rel="stylesheet" href="/s.css"><p id="p"></p>',
      );
      preview.document.pump(400, 300);
      await settle(preview);
      final style = preview.document.styles.styleOf(preview.document.byId('p'));
      expect(style.pxOf(Prop.width), 51);
      expect(fetched.requested, isEmpty);
    });

    test('the page title reaches the host when the document loads', () {
      final preview = open('<title>Guide</title><p>x</p>', {});
      addTearDown(preview.dispose);
      expect(host.title, 'Guide');
      expect(preview.title, 'Guide');
    });
  });
}

final class _RecordingFetcher implements RemoteFetcher {
  _RecordingFetcher(this.files);

  final Map<String, String> files;
  final List<String> requested = [];

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    requested.add(url.toString());
    final content = files[url.toString()];
    if (content == null) {
      return RemoteResponse(
        status: 404,
        bytes: Uint8List(0),
        url: url.toString(),
      );
    }
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(content)),
      url: url.toString(),
    );
  }
}
