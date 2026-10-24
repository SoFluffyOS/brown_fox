import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/docs/guide/index.html';

void main() {
  late RecordingNavigationHost host;
  late PreviewSession preview;

  PreviewSession open(String html, {Map<String, String> files = const {}}) {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _FilesFetcher(files),
    )..reload(html);
    // No view is attached, so the test tells the controller what it measured.
    session.controller.updateExtent(session.document.pump(400, 100), 100);
    return session;
  }

  setUp(() => host = RecordingNavigationHost());

  tearDown(() => preview.dispose());

  group('fragment links', () {
    test('scroll the page and tell the host the new address', () {
      preview = open(
        '<p>x</p><a href="#end">end</a><div style="height:900px"></div><p id="end">e</p>',
      );
      final interaction = InteractionController(preview.document);
      preview.attachInteraction(interaction);
      interaction.onLink?.call('#end', null);
      expect(preview.controller.scrollY, greaterThan(0));
      expect(host.fragments.single.toString(), '$_pageUrl#end');
      interaction.onLink?.call('index.html#end', null);
      expect(host.fragments.last.toString(), '$_pageUrl#end');
      interaction.onLink?.call('#', null);
      expect(preview.controller.scrollY, 0);
      expect(host.fragments.last.toString(), _pageUrl);
      expect(host.navigations, isEmpty);
    });
  });

  group('jumping to a fragment', () {
    test('scrolls without telling the host', () {
      preview = open(
        '<p>x</p><div style="height:900px"></div><p id="café">e</p>',
      );
      preview.scrollToFragment('caf%C3%A9');
      expect(preview.controller.scrollY, greaterThan(0));
      expect(host.fragments, isEmpty);
      preview.scrollToFragment('');
      expect(preview.controller.scrollY, 0);
    });
  });

  group('background links', () {
    test('a middle click asks for a new tab behind', () {
      preview = open('<a href="next.html">go</a>');
      final interaction = InteractionController(preview.document);
      preview.attachInteraction(interaction);
      interaction.onBackgroundLink?.call('next.html');
      final entry = host.navigations.single;
      expect(entry.newTab, isTrue);
      expect(entry.background, isTrue);
      expect(entry.uri.toString(), 'https://site.example/docs/guide/next.html');
    });
  });

  group('icons', () {
    test('the page names its icon', () {
      preview = open(
        '<head><link rel="apple-touch-icon" href="/touch.png">'
        '<link rel="shortcut icon" href="img/fav.png"></head><p>x</p>',
      );
      expect(preview.faviconUrl, 'https://site.example/docs/guide/img/fav.png');
    });

    test('a touch icon stands in when there is no plain one', () {
      preview = open(
        '<head><link rel="apple-touch-icon" href="/touch.png"></head>',
      );
      expect(preview.faviconUrl, 'https://site.example/touch.png');
    });

    test('no link, no icon', () {
      preview = open('<p>x</p>');
      expect(preview.faviconUrl, isNull);
    });
  });

  group('find', () {
    test(
      'counts matches, moves between them and scrolls to the one in focus',
      () {
        preview = open(
          '<p>needle one</p><div style="height:400px"></div><p>another needle</p>',
        );
        expect(preview.find.search('needle'), 2);
        expect(preview.find.index, 0);
        expect(preview.controller.scrollY, 0);
        preview.find.next();
        expect(preview.find.index, 1);
        expect(preview.controller.scrollY, greaterThan(0));
        preview.find.next();
        expect(preview.find.index, 0);
        preview.find.previous();
        expect(preview.find.index, 1);
        preview.find.clear();
        expect(preview.find.count, 0);
        expect(preview.find.index, -1);
      },
    );

    test('a new page keeps the search going on the new text', () {
      preview = open('<p>needle</p>');
      preview.find.search('needle');
      preview.reload('<p>needle needle needle</p>');
      expect(preview.find.count, 3);
    });

    test('no match is zero and does not move', () {
      preview = open('<p>hay</p>');
      expect(preview.find.search('needle'), 0);
      preview.find.next();
      expect(preview.find.index, -1);
    });
  });

  group('zoom and progress', () {
    test('zoom stays when the page is replaced', () {
      preview = open('<p>x</p>');
      preview.controller.zoom = 1.5;
      preview.reload('<p>y</p>');
      expect(preview.controller.zoom, 1.5);
    });

    test('progress follows the files a page asked for', () async {
      preview = open(
        '<link rel="stylesheet" href="a.css"><link rel="stylesheet" href="b.css">',
        files: {
          'https://site.example/docs/guide/a.css': 'p{}',
          'https://site.example/docs/guide/b.css': 'p{}',
        },
      );
      expect(preview.loadProgress.value, lessThan(1));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(preview.loadProgress.value, 1);
    });
  });
}

final class _FilesFetcher implements RemoteFetcher {
  _FilesFetcher(this.files);

  final Map<String, String> files;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final content = files[url.toString()];
    if (content == null) return null;
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(content.codeUnits),
      url: url.toString(),
    );
  }
}
