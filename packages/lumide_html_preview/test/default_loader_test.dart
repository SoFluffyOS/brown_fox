import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';
import 'package:path/path.dart' as p;

const _site = 'https://site.example/';

Uint8List _picture(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var index = 0; index < rgba.length; index += 4) {
    rgba[index + 2] = 200;
    rgba[index + 3] = 255;
  }
  return encodePng(rgba, width, height);
}

/// The files of the page, by name.
Map<String, Uint8List> _files() => {
  'style.css': utf8.encode(
    '@font-face { font-family: Probe; src: url(probe.woff2) format("woff2") }'
    ' #box { width: 123px } p { font-family: Probe, serif }',
  ),
  'app.js': utf8.encode(
    'document.getElementById("out").textContent = "ran";',
  ),
  'pic.png': _picture(20, 10),
  'probe.woff2': File('test/fixtures/inter-cyrillic.woff2').readAsBytesSync(),
};

const _html =
    '<html><head><link rel="stylesheet" href="style.css"></head><body>'
    '<div id="box"></div><p id="out">waiting</p>'
    '<img id="pic" src="pic.png"><script src="app.js"></script>'
    '</body></html>';

/// Answers from [_files] with the type a server sends.
final class _Site implements RemoteFetcher {
  final Map<String, Uint8List> files = _files();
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
    final name = address.substring(_site.length);
    final bytes = files[name];
    if (bytes == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    final type = switch (p.extension(name)) {
      '.css' => 'text/css',
      '.js' => 'text/javascript',
      '.png' => 'image/png',
      _ => 'font/woff2',
    };
    return RemoteResponse(
      status: 200,
      bytes: bytes,
      url: address,
      headers: {'content-type': type},
    );
  }
}

void main() {
  late RecordingPreviewHost host;
  late FontResolver fonts;

  setUp(() {
    host = RecordingPreviewHost();
    fonts = FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem');
  });

  /// Waits until the page has everything: its sheet applied, its script
  /// run, its picture decoded and its font drawn.
  Future<void> expectLoaded(WidgetTester tester, PreviewSession session) async {
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 200; attempt++) {
        final document = session.document..pump(400, 300);
        final pictured = document.layout.width(document.byId('pic')) == 20;
        final fontIn =
            fonts.resolve('Probe, serif').family?.startsWith('fx') ?? false;
        if (pictured && fontIn && session.isNetworkIdle) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    final document = session.document;
    final box = document.byId('box');
    expect(document.styles.styleOf(box).pxOf(Prop.width), 123);
    expect(document.arena.textContent(document.byId('out')), 'ran');
    expect(document.layout.width(document.byId('pic')), 20);
    expect(fonts.resolve('Probe, serif').family, startsWith('fx'));
  }

  testWidgets('the default loader loads a page from disk with its '
      'stylesheet, script, picture and font', (tester) async {
    final directory = Directory.systemTemp.createTempSync('fluffy_default');
    addTearDown(() => directory.deleteSync(recursive: true));
    for (final MapEntry(key: name, value: bytes) in _files().entries) {
      File(p.join(directory.path, name)).writeAsBytesSync(bytes);
    }
    final entry = p.join(directory.path, 'index.html');
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: entry,
      fonts: fonts,
    );
    addTearDown(session.dispose);
    await tester.runAsync(() async => session.reload(_html));
    await expectLoaded(tester, session);
    expect(
      session.dependencies,
      containsAll([
        entry,
        p.join(directory.path, 'style.css'),
        p.join(directory.path, 'app.js'),
      ]),
    );
  });

  testWidgets('the default loader loads a web page with its stylesheet, '
      'script, picture and font', (tester) async {
    final site = _Site();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _site,
      fonts: fonts,
      remote: site,
    );
    addTearDown(session.dispose);
    await tester.runAsync(() async {
      session.reload(_html);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await expectLoaded(tester, session);
    expect(
      site.requested,
      containsAll([
        '${_site}style.css',
        '${_site}app.js',
        '${_site}pic.png',
        '${_site}probe.woff2',
      ]),
    );
  });

  testWidgets('a streamed body is loaded once it is all here', (tester) async {
    final site = _Site();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _site,
      fonts: fonts,
      remote: site,
    );
    addTearDown(session.dispose);
    final blank = session.document;
    await tester.runAsync(() async {
      session.reloadStream(
        Stream.fromIterable([
          utf8.encode(_html.substring(0, 60)),
          utf8.encode(_html.substring(60)),
        ]),
        decoder: Utf8ChunkDecoder.new,
        decodeWhole: (bytes) => utf8.decode(bytes),
      );
      expect(session.isWorking, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(identical(session.document, blank), isFalse);
    await expectLoaded(tester, session);
  });
}
