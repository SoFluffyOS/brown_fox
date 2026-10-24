import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Answers a stylesheet only when the test says so.
final class _HeldFetcher implements RemoteFetcher {
  final Map<String, String> files = {};
  final Map<String, Completer<void>> gates = {};

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    await (gates[address] ??= Completer()).future;
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(files[address] ?? '')),
      url: address,
    );
  }
}

String _bigPage({String head = ''}) {
  final items = StringBuffer();
  for (var index = 0; index < 4000; index++) {
    items.write('<li class="item">item $index</li>');
  }
  return '<html><head><style>.item { color: red } #last { width: 9px }'
      '</style>$head</head><body><ul>$items</ul><p id="last">end</p>'
      '</body></html>';
}

Future<void> _until(bool Function() done) async {
  for (var turn = 0; turn < 2000 && !done(); turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late PreviewSession session;

  PreviewSession open({RemoteFetcher? remote}) => PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: 'https://site.test/index.html',
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    remote: remote,
    styleSlice: Duration.zero,
  );

  tearDown(() => session.dispose());

  test('a large page is styled in slices and shown once styled', () async {
    session = open();
    final blank = session.document;
    session.reload(_bigPage());
    expect(identical(session.document, blank), isTrue);
    expect(session.stagedDocument?.byId('last'), isNot(DocumentArena.noNode));
    await _until(() => !identical(session.document, blank));
    final shown = session.document;
    expect(session.stagedDocument, isNull);
    expect(shown.styles.styleOf(shown.byId('last')).pxOf(Prop.width), 9);
    final whole = FluffyDocument()..loadString(_bigPage());
    for (var node = 0; node < shown.arena.length; node++) {
      if (!shown.arena.isElement(node)) continue;
      expect(shown.styles.styleOf(node), whole.styles.styleOf(node));
    }
  });

  test('a small page is styled and shown at once', () {
    session = open()..reload('<p id="p" style="width: 5px">x</p>');
    final p = session.document.byId('p');
    expect(p, isNot(DocumentArena.noNode));
    expect(session.document.styles.styleOf(p).pxOf(Prop.width), 5);
  });

  test(
    'a sheet that lands while the page is styled is applied after',
    () async {
      final remote = _HeldFetcher()
        ..files['https://site.test/late.css'] = '#last { width: 13px }';
      session = open(remote: remote);
      final blank = session.document;
      // A print sheet does not hold back the first paint, but still loads.
      session.reload(
        _bigPage(
          head: '<link rel="stylesheet" href="late.css" media="print, screen">',
        ),
      );
      remote.gates.putIfAbsent('https://site.test/late.css', Completer.new);
      await Future<void>.delayed(Duration.zero);
      remote.gates['https://site.test/late.css']?.complete();
      await _until(() => !identical(session.document, blank));
      await _until(() {
        final document = session.document;
        return document.styles
                .styleOf(document.byId('last'))
                .pxOf(Prop.width) ==
            13;
      });
      final document = session.document;
      expect(
        document.styles.styleOf(document.byId('last')).pxOf(Prop.width),
        13,
      );
    },
  );

  test('a page left while it is styled is never shown', () async {
    session = open();
    final blank = session.document;
    session.reload(_bigPage());
    session.reload('<p id="small">small</p>');
    expect(session.document.byId('small'), isNot(DocumentArena.noNode));
    final small = session.document;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(identical(session.document, small), isTrue);
    expect(identical(session.document, blank), isFalse);
  });
}
