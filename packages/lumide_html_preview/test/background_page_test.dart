import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _url = 'https://site.example/page.html';

final class _NotFound implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async =>
      RemoteResponse(status: 404, bytes: Uint8List(0), url: url.toString());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingPreviewHost host;
  late PreviewSession session;

  setUp(() {
    host = RecordingPreviewHost();
    session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _url,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _NotFound(),
    );
    final text = List.filled(40, '<p>Some words to shape on a line.</p>');
    session.reload(
      '<script>document.addEventListener("visibilitychange", '
      '() => console.log(document.visibilityState));</script>${text.join()}',
      entryPath: _url,
    );
  });

  tearDown(() => session.dispose());

  test('a page in the background lets go of text and layout', () {
    final document = session.document;
    final height = document.pump(400, 300);
    expect(document.layout.paragraphs.length, greaterThan(0));
    session
      ..setPageVisible(visible: false)
      ..releaseCaches();
    expect(host.consoleLines, ['hidden']);
    expect(document.layout.paragraphs.length, 0);
    expect(document.layout.store.runs, isEmpty);
    session.setPageVisible(visible: true);
    expect(host.consoleLines, ['hidden', 'visible']);
    expect(document.pump(400, 300), height);
  });

  test('a page loaded while hidden starts hidden', () {
    session
      ..setPageVisible(visible: false)
      ..reload(
        '<script>console.log("loaded " + document.visibilityState)</script>',
        entryPath: _url,
      );
    expect(session.isPageVisible, isFalse);
    expect(host.consoleLines, ['hidden', 'loaded hidden']);
  });

  test('a discarded page leaves an empty one until the next load', () {
    final document = session.document;
    session.discardPage();
    expect(document.isDisposed, isTrue);
    expect(session.document.arena.length, lessThan(8));
    session.reload('<p>back</p>', entryPath: _url);
    expect(session.document.arena.textContent(0), contains('back'));
  });
}
