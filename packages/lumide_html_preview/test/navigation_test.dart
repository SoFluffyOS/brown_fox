import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/docs/guide/index.html';

void main() {
  PreviewSession open(PreviewHost host, String html) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _EmptyFetcher(),
    )..reload(html);
    preview.document.pump(400, 300);
    return preview;
  }

  InteractionController attach(PreviewSession preview) {
    final interaction = InteractionController(preview.document);
    preview.attachInteraction(interaction);
    return interaction;
  }

  group('links in a web page', () {
    late RecordingNavigationHost host;
    late PreviewSession preview;
    late InteractionController interaction;

    setUp(() {
      host = RecordingNavigationHost();
      preview = open(
        host,
        '<p id="top">x</p><a id="a" href="next.html">go</a>',
      );
      interaction = attach(preview);
    });

    tearDown(() => preview.dispose());

    void follow(String href, {String? target}) =>
        interaction.onLink?.call(href, target);

    test('relative, root-relative and absolute addresses navigate', () {
      follow('next.html?a=1#part');
      follow('/root');
      follow('../up/');
      follow('https://other.example/x');
      follow('//cdn.example/y');
      expect(host.navigations.map((entry) => entry.uri.toString()), [
        'https://site.example/docs/guide/next.html?a=1#part',
        'https://site.example/root',
        'https://site.example/docs/up/',
        'https://other.example/x',
        'https://cdn.example/y',
      ]);
      expect(host.navigations.every((entry) => !entry.newTab), isTrue);
      expect(host.opened, isEmpty);
    });

    test('target _blank asks for a new tab', () {
      follow('next.html', target: '_blank');
      expect(host.navigations.single.newTab, isTrue);
    });

    test('mailto and tel go to the host as external', () {
      follow('mailto:me@example.com');
      follow('tel:+123');
      expect(host.opened, ['mailto:me@example.com', 'tel:+123']);
      expect(host.navigations, isEmpty);
    });

    test('fragments stay on the page, and javascript: does nothing', () {
      follow('#top');
      follow('index.html#top');
      follow('javascript:void(0)');
      expect(host.navigations, isEmpty);
      expect(host.opened, isEmpty);
    });

    test('a script assigning location navigates', () {
      preview.reload(
        '<script>location.href = "/from-script";</script>',
        entryPath: _pageUrl,
      );
      expect(
        host.navigations.single.uri.toString(),
        'https://site.example/from-script',
      );
    });
  });

  group('forms in a web page', () {
    test('GET puts the fields in the query of the action', () {
      final host = RecordingNavigationHost();
      final preview = open(
        host,
        '<form action="/search?old=1#f"><input name="q" value="a b">'
        '<button id="go" name="s" value="1" style="display:block">go</button></form>',
      );
      addTearDown(preview.dispose);
      attach(preview).clickNode(preview.document.byId('go'));
      expect(
        host.navigations.single.uri.toString(),
        'https://site.example/search?q=a+b&s=1',
      );
      expect(host.navigations.single.body, isNull);
    });

    test('POST sends the fields as the body', () {
      final host = RecordingNavigationHost();
      final preview = open(
        host,
        '<form method="post"><input name="q" value="x&y">'
        '<button id="go" style="display:block">go</button></form>',
      );
      addTearDown(preview.dispose);
      attach(preview).clickNode(preview.document.byId('go'));
      final navigation = host.navigations.single;
      expect(navigation.uri.toString(), _pageUrl);
      expect(navigation.body?.text, 'q=x%26y');
      expect(
        navigation.body?.contentType,
        'application/x-www-form-urlencoded',
      );
    });

    test('a script that cancels the submit event stops it', () {
      final host = RecordingNavigationHost();
      final preview = open(
        host,
        '<form id="f" action="/s"><button id="go" style="display:block">go</button></form>'
        '<script>document.getElementById("f").addEventListener("submit",'
        ' e => e.preventDefault());</script>',
      );
      addTearDown(preview.dispose);
      attach(preview).clickNode(preview.document.byId('go'));
      expect(host.navigations, isEmpty);
    });
  });

  test('a host without navigation sends web links to openExternal', () {
    final host = RecordingPreviewHost();
    final preview = open(host, '<a href="next.html">go</a>');
    addTearDown(preview.dispose);
    attach(preview).onLink?.call('next.html', null);
    expect(host.opened, ['https://site.example/docs/guide/next.html']);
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
