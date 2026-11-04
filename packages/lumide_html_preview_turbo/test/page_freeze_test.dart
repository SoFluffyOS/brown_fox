import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _first = 'https://site.example/one.html';
const _second = 'https://site.example/two.html';

const _logger = '''
  <script>
    var visits = (globalThis.visits || 0) + 1;
    addEventListener('pageshow', (event) => console.log('show', location.pathname, event.persisted, visits));
    addEventListener('pagehide', (event) => console.log('hide', location.pathname, event.persisted));
  </script>''';

String _tall(String title, {String extra = ''}) =>
    '<title>$title</title>$_logger$extra'
    '<div style="height:3000px">$title</div>';

/// Answers every file with an empty 404, or holds requests to [hold].
final class _Fetcher implements RemoteFetcher {
  final Completer<RemoteResponse?> held = Completer();
  String? hold;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) {
    if (url.toString() == hold) return held.future;
    return Future.value(
      RemoteResponse(status: 404, bytes: Uint8List(0), url: url.toString()),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingPreviewHost host;
  late PreviewSession session;
  late TurboPageLoader loader;
  late _Fetcher fetcher;
  late List<FrozenPage> frozen;

  setUp(() {
    host = RecordingPreviewHost();
    fetcher = _Fetcher();
    frozen = [];
    session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _first,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      loader: loader = TurboPageLoader()..onPageFrozen = frozen.add,
    );
  });

  tearDown(() {
    for (final page in frozen) {
      page.dispose();
    }
    session.dispose();
  });

  void show(String html, String url, Object key) {
    session.reload(html, entryPath: url, resetScroll: true, pageKey: key);
    session.document.pump(400, 300);
    session.controller.updateExtent(
      session.document.layout.documentHeight,
      300,
    );
  }

  test('a page left for another is frozen and comes back as it was', () {
    show(_tall('One'), _first, 1);
    final firstDocument = session.document;
    session.controller.scrollTo(700);
    show(_tall('Two'), _second, 2);

    final kept = frozen.single;
    expect(kept.key, 1);
    expect(kept.entryPath, _first);
    expect(kept.title, 'One');
    expect(kept.scrollY, 700);
    expect(kept.runtime?.isFrozen, isTrue);
    expect(kept.document.layout.paragraphs.length, 0);
    final scriptChars = kept.runtime?.vm.scriptChars ?? 0;
    expect(scriptChars, greaterThan(100));
    expect(
      kept.bytes,
      greaterThan(
        FrozenPage.runtimeBytes + scriptChars * FrozenPage.scriptCharBytes,
      ),
    );
    expect(host.consoleLines, [
      'show /one.html false 1',
      'hide /one.html true',
      'show /two.html false 1',
    ]);

    frozen.clear();
    loader.restorePage(kept);
    expect(session.document, same(firstDocument));
    expect(session.entryPath, _first);
    expect(session.title, 'One');
    expect(host.title, 'One');
    expect(session.controller.scrollY, 700);
    expect(session.runtime?.isFrozen, isFalse);
    expect(host.consoleLines.skip(3), [
      'hide /two.html true',
      'show /one.html true 1',
    ]);
    expect(frozen.single.key, 2);
  });

  test('a page renamed after a fragment link is kept under its new key', () {
    show(_tall('One'), _first, 1);
    session.pageKey = 5;
    show(_tall('Two'), _second, 2);
    expect(frozen.single.key, 5);
  });

  test('a reload of the same page is not kept', () {
    show(_tall('One'), _first, 1);
    show(_tall('One again'), _first, 1);
    expect(frozen, isEmpty);
  });

  test('a page with an unload listener is not kept', () {
    show(
      _tall(
        'One',
        extra: '<script>addEventListener("unload", () => {});</script>',
      ),
      _first,
      1,
    );
    show(_tall('Two'), _second, 2);
    expect(frozen, isEmpty);
  });

  test('a page still fetching is not kept', () {
    fetcher.hold = 'https://site.example/slow.png';
    show(_tall('One', extra: '<img src="slow.png">'), _first, 1);
    show(_tall('Two'), _second, 2);
    expect(frozen, isEmpty);
  });

  test('a script fetch still on its way is answered once shown again', () async {
    fetcher.hold = 'https://site.example/data';
    show(
      _tall(
        'One',
        extra:
            '<script>fetch("data").then(r => r.text()).then(t => console.log("got", t));</script>',
      ),
      _first,
      1,
    );
    show(_tall('Two'), _second, 2);
    final kept = frozen.single;
    fetcher.held.complete(
      RemoteResponse(
        status: 200,
        bytes: Uint8List.fromList('late'.codeUnits),
        url: 'https://site.example/data',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(host.consoleLines.where((line) => line.startsWith('got')), isEmpty);
    frozen.clear();
    loader.restorePage(kept);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    kept.runtime?.vm.runMicrotasks();
    expect(host.consoleLines.last, 'got late');
  });

  test('a host without a listener disposes every page as before', () {
    loader.onPageFrozen = null;
    show(_tall('One'), _first, 1);
    final firstDocument = session.document;
    show(_tall('Two'), _second, 2);
    expect(firstDocument.isDisposed, isTrue);
  });
}
