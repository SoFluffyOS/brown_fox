import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

/// A styled list, a title and a script, by default larger than a page that
/// is parsed where it is shown.
String _bigPage(String marker, {int count = 40000}) {
  final items = StringBuffer();
  for (var index = 0; index < count; index++) {
    items.write('<li class="item n$index">item $index of the list</li>');
  }
  return '<!doctype html><html><head><title>$marker</title>'
      '<style>#last { width: 21px } .item { color: red }</style></head>'
      '<body><ul id="list">$items<li id="last">end</li></ul>'
      '<script>document.title = document.title + " ran";</script>'
      '</body></html>';
}

String _decodeUtf8(Uint8List bytes) => utf8.decode(bytes);

Future<void> _until(bool Function() done) async {
  for (var attempt = 0; attempt < 500 && !done(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late HtmlParseWorker worker;
  late RecordingPreviewHost host;
  late PreviewSession session;
  late TurboPageLoader loader;

  setUp(() async {
    worker = await HtmlParseWorker.spawn();
    host = RecordingPreviewHost();
    session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/page.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      loader: loader = TurboPageLoader(parseWorker: worker),
    );
  });

  tearDown(() {
    session.dispose();
    worker.close();
  });

  test(
    'a large page is parsed on the worker and shows as if parsed here',
    () async {
      final html = _bigPage('worker');
      expect(html.length, greaterThan(TurboPageLoader.wholeInPlaceBytes));
      final blank = session.document;
      LoadTrace? trace;
      loader.onLoadTrace = (milestone, loadTrace) => trace = loadTrace;
      session.reload(html);
      // The page on screen stays until the parse comes back.
      expect(identical(session.document, blank), isTrue);
      await _until(() => !identical(session.document, blank));
      final shown = session.document;
      final last = shown.byId('last');
      expect(last, isNot(DocumentArena.noNode));
      expect(shown.styles.styleOf(last).pxOf(Prop.width), 21);
      expect(shown.arena.childCount(shown.byId('list')), 40001);
      expect(session.title, 'worker ran');
      final parsedHere = trace?.parseHere ?? Duration.zero;
      expect(parsedHere, greaterThan(Duration.zero));
      expect(parsedHere, lessThanOrEqualTo(trace?.parse ?? Duration.zero));

      final here = FluffyDocument()..loadString(html);
      expect(
        shown.arena.textContent(shown.byId('list')),
        here.arena.textContent(here.byId('list')),
      );
      expect(shown.parsed?.scriptNodes, here.parsed?.scriptNodes);
    },
  );

  test('a newer reload wins over a parse still on the worker', () async {
    session.reload(_bigPage('first'));
    session.reload('<p id="small">small</p>');
    expect(session.document.byId('small'), isNot(DocumentArena.noNode));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(session.document.byId('small'), isNot(DocumentArena.noNode));
    expect(session.document.byId('last'), DocumentArena.noNode);
  });

  test('a small page is parsed at once, without the worker', () {
    session.reload('<p id="p">x</p>');
    expect(session.document.byId('p'), isNot(DocumentArena.noNode));
  });

  test('a page that parses within a frame is parsed at once, without the '
      'worker', () {
    final html = _bigPage('here', count: 3000);
    expect(HtmlParseWorker.shouldParse(html.length), isTrue);
    session.reload(html);
    expect(session.document.byId('last'), isNot(DocumentArena.noNode));
    session.reloadBytes(Uint8List.fromList(utf8.encode(html)), _decodeUtf8);
    expect(session.document.byId('last'), isNot(DocumentArena.noNode));
    expect(worker.requests, 0);
  });

  test('bytes of a large page are decoded and parsed on the worker', () async {
    final bytes = Uint8List.fromList(utf8.encode(_bigPage('café')));
    final blank = session.document;
    session.reloadBytes(bytes, _decodeUtf8);
    await _until(() => !identical(session.document, blank));
    expect(session.title, 'café ran');
    expect(session.document.byId('last'), isNot(DocumentArena.noNode));
  });

  test('a closed worker leaves the parse to the session', () async {
    worker.close();
    session.reload(_bigPage('closed'));
    expect(session.document.byId('last'), isNot(DocumentArena.noNode));
  });
}
