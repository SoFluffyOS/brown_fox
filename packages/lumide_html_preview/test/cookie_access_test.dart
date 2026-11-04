import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  PreviewSession open(String url, CookieAccess? cookies, String html) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: url,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _NoNetwork(),
      cookies: cookies,
      extensions: const [NetExtension()],
    );
    preview.reload(html);
    preview.document.pump(400, 300);
    return preview;
  }

  String shown(PreviewSession preview) {
    final node = preview.document.byId('o');
    return preview.document.arena.textContent(node);
  }

  test('document.cookie reads and writes through the host for a web page', () {
    final access = _RecordingCookies('jar=1');
    final preview = open(
      'https://site.example/a/b.html',
      access,
      '<p id="o"></p><script>'
          'document.cookie = "w=2; Path=/";'
          'document.getElementById("o").textContent = document.cookie;'
          '</script>',
    );
    addTearDown(preview.dispose);
    expect(shown(preview), 'jar=1');
    expect(access.written, [
      (Uri.parse('https://site.example/a/b.html'), 'w=2; Path=/'),
    ]);
  });

  test('a local file keeps document.cookie to itself', () {
    final access = _RecordingCookies('jar=1');
    final preview = open(
      '/tmp/page.html',
      access,
      '<p id="o"></p><script>'
          'document.cookie = "w=2";'
          'document.getElementById("o").textContent = document.cookie;'
          '</script>',
    );
    addTearDown(preview.dispose);
    expect(shown(preview), 'w=2');
    expect(access.written, isEmpty);
  });

  test('without a host the page remembers what it wrote', () {
    final preview = open(
      'https://site.example/',
      null,
      '<p id="o"></p><script>'
          'document.cookie = "w=2";'
          'document.getElementById("o").textContent = document.cookie;'
          '</script>',
    );
    addTearDown(preview.dispose);
    expect(shown(preview), 'w=2');
  });
}

final class _RecordingCookies implements CookieAccess {
  _RecordingCookies(this.value);

  final String value;
  final List<(Uri, String)> written = [];

  @override
  String cookiesFor(Uri page) => value;

  @override
  void setCookie(Uri page, String cookie) => written.add((page, cookie));
}

final class _NoNetwork implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => null;
}
