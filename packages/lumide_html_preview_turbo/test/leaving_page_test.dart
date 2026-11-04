import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _first = 'https://site.example/one.html';
const _second = 'https://site.example/two.html';

/// Answers every file with an empty 404.
final class _Fetcher implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) => Future.value(
    RemoteResponse(status: 404, bytes: Uint8List(0), url: url.toString()),
  );
}

HtmlChunkDecoder _utf8Chunks() => Utf8ChunkDecoder();

String _utf8Whole(Uint8List bytes) => utf8.decode(bytes, allowMalformed: true);

Future<void> _until(bool Function() done) async {
  for (var attempt = 0; attempt < 200 && !done(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A tall page whose timer and animation frames log, each a bounded number
/// of times.
final _busy = '''
  <title>One</title>
  <script>
    let timers = 0;
    let frames = 0;
    const timer = setInterval(() => {
      console.log('timer');
      if (++timers >= 50) clearInterval(timer);
    }, 5);
    const frame = () => {
      console.log('frame');
      if (++frames < 50) requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
  </script>
  <div style="height:300px">top</div>
  ${'<p>a line of the rest of the page</p>' * 3000}''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingPreviewHost host;
  late PreviewSession session;
  late TurboPageLoader loader;
  late List<FrozenPage> frozen;

  setUp(() {
    host = RecordingPreviewHost();
    frozen = [];
    session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _first,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _Fetcher(),
      loader: loader = TurboPageLoader()..onPageFrozen = frozen.add,
    );
  });

  tearDown(() {
    for (final page in frozen) {
      page.dispose();
    }
    session.dispose();
  });

  test('a page a load replaces runs no timers or animation frames and lays '
      'out nothing new until the next page shows, and carries on when it '
      'comes back', () async {
    session.reload(_busy, entryPath: _first, resetScroll: true, pageKey: 1);
    final old = session.document;
    final runtime = session.runtime;
    if (runtime == null) fail('the page has no scripts');
    old.pump(400, 300, visibleBottom: 300);
    expect(old.hasEstimates, isTrue);
    runtime
      ..tick(const Duration(milliseconds: 20))
      ..tick(const Duration(milliseconds: 40));
    expect(host.consoleLines, containsAll(['timer', 'frame']));

    final body = StreamController<List<int>>();
    addTearDown(body.close);
    session.reloadStream(
      body.stream,
      decoder: _utf8Chunks,
      decodeWhole: _utf8Whole,
      entryPath: _second,
      resetScroll: true,
      pageKey: 2,
    );
    expect(session.document, same(old));
    expect(runtime.needsFrame, isFalse);
    final heard = host.consoleLines.length;
    runtime
      ..tick(const Duration(milliseconds: 60))
      ..tick(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(host.consoleLines, hasLength(heard));
    expect(old.layoutAhead(300), isNull);
    final laidOutTo = old.layout.deferral.laidOutTo;
    old.pump(400, 300, visibleBottom: 3000);
    expect(old.layout.deferral.laidOutTo, laidOutTo);

    body.add(utf8.encode('<title>Two</title><p>two</p>'));
    await body.close();
    await _until(() => !identical(session.document, old));
    expect(session.title, 'Two');

    final kept = frozen.single;
    loader.restorePage(kept);
    frozen.clear();
    expect(session.document, same(old));
    expect(old.layoutAhead(300), isNotNull);
    runtime
      ..tick(const Duration(milliseconds: 100))
      ..tick(const Duration(milliseconds: 120));
    expect(host.consoleLines.length, greaterThan(heard));
  });
}
