import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/index.html';

final class _Policy implements PagePolicy {
  final List<String> declared = [];
  final List<(String, String?)> scripts = [];

  @override
  void declareContentSecurityPolicy(Uri page, String policy) =>
      declared.add('csp $page $policy');

  @override
  void declareReferrerPolicy(Uri page, String policy) =>
      declared.add('referrer $page $policy');

  @override
  bool allowsInlineScript(Uri page, String source, {String? nonce}) {
    scripts.add((source.trim(), nonce));
    return nonce == 'good';
  }

  @override
  bool allowsInlineStyle(Uri page, String source, {String? nonce}) =>
      nonce == 'good';
}

void main() {
  test('meta policies are declared and inline code is judged', () {
    final policy = _Policy();
    final host = RecordingNavigationHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _EmptyFetcher(),
      policy: policy,
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<html><head>'
      '<meta http-equiv="Content-Security-Policy" '
      "content=\"script-src 'nonce-good'\">"
      '<meta name="referrer" content="no-referrer">'
      '<style>#a { color: rgb(255, 0, 0) }</style>'
      '<style nonce="good">#b { color: rgb(0, 0, 255) }</style>'
      '</head><body><p id="a">a</p><p id="b">b</p>'
      '<script>document.title = "bad"</script>'
      '<script nonce="good">document.getElementById("b").textContent = "ran"'
      '</script></body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    expect(policy.declared, [
      "csp $_pageUrl script-src 'nonce-good'",
      'referrer $_pageUrl no-referrer',
    ]);
    expect(policy.scripts.map((script) => script.$2), [null, 'good']);
    final arena = preview.document.arena;
    expect(arena.textContent(preview.document.byId('b')), 'ran');
    expect(preview.title, isNot('bad'));
    final styles = preview.document.styles;
    expect(styles.styleOf(preview.document.byId('a')).color, 0xFF000000);
    expect(styles.styleOf(preview.document.byId('b')).color, 0xFF0000FF);
  });

  test('a local file is not judged', () {
    final policy = _Policy();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingNavigationHost(),
      entryPath: '/tmp/page.html',
      policy: policy,
    );
    addTearDown(preview.dispose);
    preview.reload('<script>document.title = "x"</script>');
    expect(policy.scripts, isEmpty);
    expect(policy.declared, isEmpty);
  });
}

final class _EmptyFetcher implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => RemoteResponse(
    status: 404,
    bytes: Uint8List(0),
    url: url.toString(),
  );
}
