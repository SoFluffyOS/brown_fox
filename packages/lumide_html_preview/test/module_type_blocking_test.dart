import 'dart:convert';
import 'dart:typed_data';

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

  test('a module script sent as a type that is not JavaScript is refused '
      'without nosniff, and its element is told so', () async {
    final preview = await open(
      '<script type="module" src="/m.php" $onError>'
      '</script>',
      {
        'https://site.example/m.php': (
          setRan,
          {'content-type': 'application/octet-stream'},
        ),
      },
    );
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), '');
    expect(attribute(preview, 'data-error'), 'yes');
  });

  test('a module script sent with no type is refused', () async {
    final preview = await open(
      '<script type="module" src="/m.js" $onError>'
      '</script>',
      {
        'https://site.example/m.js': (setRan, const {}),
      },
    );
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), '');
    expect(attribute(preview, 'data-error'), 'yes');
  });

  test('a module script sent as JavaScript runs', () async {
    final preview = await open(
      '<script type="module" src="/m.js" $onError>'
      '</script>',
      {
        'https://site.example/m.js': (
          setRan,
          {'content-type': 'text/javascript; charset=utf-8'},
        ),
      },
    );
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), 'yes');
    expect(attribute(preview, 'data-error'), '');
  });

  test('a module an import names is refused as well, so the module that '
      'imports it does not run', () async {
    final preview = await open(
      '<script type="module">import "/dep.js"; $setRan</script>',
      {
        'https://site.example/dep.js': (
          'export const x = 1;',
          {'content-type': 'text/plain'},
        ),
      },
    );
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-ran'), '');
  });

  test('a file one page uses as a classic script and as a module is '
      'refused only as the module', () async {
    final preview = await open(
      '<script src="/both.js"></script>'
      '<script type="module" src="/both.js" $onError></script>',
      {
        'https://site.example/both.js': (
          'document.getElementById("p").setAttribute("data-count", "1");',
          {'content-type': 'text/plain'},
        ),
      },
    );
    addTearDown(preview.dispose);
    expect(attribute(preview, 'data-count'), '1');
    expect(attribute(preview, 'data-error'), 'yes');
  });
}
