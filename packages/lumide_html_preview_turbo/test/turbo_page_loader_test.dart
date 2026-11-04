import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _site = 'https://site.example/';

/// A large script, compiled on the worker when there is one.
final _bigScript =
    '${List.generate(4000, (index) => 'function f$index() { return $index; }').join('\n')}\n'
    'document.getElementById("out").textContent = "big " + f3999();';

/// A page larger than the loader parses in place.
final _bigPage =
    '<html><head><link rel="stylesheet" href="style.css"></head><body>'
    '<div id="box"></div><p id="out">waiting</p>'
    '<script src="app.js"></script>'
    '${List.filled(50000, '<p class="row">a row of the page text</p>').join()}'
    '</body></html>';

final class _Site implements RemoteFetcher {
  final Map<String, String> files = {
    '${_site}style.css': '#box { width: 77px } .row { margin: 0 }',
    '${_site}app.js': _bigScript,
  };

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    final text = files[address];
    if (text == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(text)),
      url: address,
      headers: {
        'content-type': switch (address.endsWith('.js')) {
          true => 'text/javascript',
          false => 'text/css',
        },
      },
    );
  }
}

Future<void> _until(bool Function() done) async {
  for (var attempt = 0; attempt < 400 && !done(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PreviewSession open({PageLoader? loader}) => PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: _site,
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    remote: _Site(),
    loader: loader,
  );

  /// What a loaded page shows: its text, a styled width and its height.
  ({String out, double? width, int nodes}) loadedState(PreviewSession page) {
    final document = page.document;
    final out = document.byId('out');
    if (out == DocumentArena.noNode) return (out: '', width: null, nodes: 0);
    return (
      out: document.arena.textContent(out),
      width: document.styles.styleOf(document.byId('box')).pxOf(Prop.width),
      nodes: document.arena.length,
    );
  }

  test(
    'the turbo loader parses a large page and compiles its script on the '
    'workers, and the page comes out as the default loader makes it',
    () async {
      expect(_bigPage.length, greaterThan(TurboPageLoader.wholeInPlaceBytes));
      final parser = await HtmlParseWorker.spawn();
      final compiler = await ScriptCompileWorker.spawn();
      addTearDown(() {
        parser.close();
        compiler.close();
      });
      final traces = <LoadMilestone>[];
      final loader = TurboPageLoader(
        parseWorker: parser,
        compileWorker: compiler,
        onLoadTrace: (milestone, _) => traces.add(milestone),
      );
      final turbo = open(loader: loader);
      final plain = open();
      addTearDown(turbo.dispose);
      addTearDown(plain.dispose);

      final blank = turbo.document;
      turbo.reload(_bigPage);
      // The page on screen stays while the worker parses the new one.
      expect(identical(turbo.document, blank), isTrue);
      plain.reload(_bigPage);
      await _until(
        () =>
            loadedState(turbo).out.startsWith('big') &&
            loadedState(plain).out.startsWith('big'),
      );
      expect(loadedState(turbo), loadedState(plain));
      expect(loadedState(turbo).out, 'big 3999');
      expect(loadedState(turbo).width, 77);
      await _until(() => traces.contains(LoadMilestone.settled));
      final trace = loader.loadTrace;
      if (trace == null) fail('the load was not traced');
      expect(trace.parseHere, lessThan(trace.parse));
    },
  );

  test('a loader serves one session', () {
    final loader = TurboPageLoader();
    final first = open(loader: loader);
    addTearDown(first.dispose);
    expect(() => open(loader: loader), throwsStateError);
  });
}
