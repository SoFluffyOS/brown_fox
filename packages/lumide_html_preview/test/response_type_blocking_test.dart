import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/index.html';

/// Answers each address with its text and the headers given for it.
final class _TypedFetcher implements RemoteFetcher {
  _TypedFetcher(this.files);

  final Map<String, (String, Map<String, String>)> files;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    final file = files[address];
    if (file == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    final (text, responseHeaders) = file;
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(text)),
      url: address,
      headers: responseHeaders,
    );
  }
}

const _nosniff = {'x-content-type-options': 'nosniff'};

void main() {
  Future<PreviewSession> open(
    String body,
    Map<String, (String, Map<String, String>)> files,
  ) async {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _TypedFetcher(files),
    );
    preview.reload(
      '<html><head></head><body><p id="p"></p>$body</body></html>',
    );
    preview.document.pump(400, 300);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    preview.document.pump(400, 300);
    return preview;
  }

  String attribute(PreviewSession preview, String name) {
    final arena = preview.document.arena;
    final value = arena.attribute(
      preview.document.byId('p'),
      arena.atoms.intern(name),
    );
    return value ?? '';
  }

  const setRan =
      'document.getElementById("p").setAttribute("data-ran", "yes");';
  const onError =
      'onerror="document.getElementById(\'p\').setAttribute(\'data-error\', '
      '\'yes\')"';

  test('a script sent with nosniff and a type that is not script is '
      'refused, and its element is told so', () async {
    final preview = await open('<script src="/app.php" $onError></script>', {
      'https://site.example/app.php': (
        setRan,
        {'content-type': 'application/octet-stream', ..._nosniff},
      ),
    });
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), '');
    expect(attribute(preview, 'data-error'), 'yes');
  });

  test('a script sent with nosniff and a script type runs', () async {
    final preview = await open('<script src="/app.js" $onError></script>', {
      'https://site.example/app.js': (
        setRan,
        {'content-type': 'text/javascript; charset=utf-8', ..._nosniff},
      ),
    });
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), 'yes');
    expect(attribute(preview, 'data-error'), '');
  });

  test('a script sent without nosniff runs whatever its type, unless it is '
      'a picture, a sound, a video or CSV', () async {
    final preview = await open(
      '<script src="/plain.php"></script>'
      '<script src="/picture.php" $onError></script>',
      {
        'https://site.example/plain.php': (
          setRan,
          {'content-type': 'application/octet-stream'},
        ),
        'https://site.example/picture.php': (
          'document.getElementById("p").setAttribute("data-picture", "ran");',
          {'content-type': 'image/png'},
        ),
      },
    );
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), 'yes');
    expect(attribute(preview, 'data-picture'), '');
    expect(attribute(preview, 'data-error'), 'yes');
  });

  test('a style sheet sent with nosniff and a type other than text/css is '
      'not applied', () async {
    final preview = await open(
      '<link rel="stylesheet" href="/a.php">'
      '<link rel="stylesheet" href="/b.css">',
      {
        'https://site.example/a.php': (
          '#p { width: 11px }',
          {'content-type': 'text/plain', ..._nosniff},
        ),
        'https://site.example/b.css': (
          '#p { height: 12px }',
          {'content-type': 'text/css', ..._nosniff},
        ),
      },
    );
    addTearDown(preview.dispose);
    final style = preview.document.styles.styleOf(preview.document.byId('p'));
    expect(style.pxOf(Prop.width), isNot(11));
    expect(style.pxOf(Prop.height), 12);
  });
}
