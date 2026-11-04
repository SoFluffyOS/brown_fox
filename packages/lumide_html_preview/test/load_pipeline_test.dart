import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';

const _page = 'https://site.example/index.html';

/// Answers each request when the test releases it, so the order and the
/// delay of arrivals are the test's to choose.
final class _DelayedFetcher implements RemoteFetcher {
  _DelayedFetcher(this.files);

  final Map<String, Object> files;
  final Map<String, Completer<void>> _gates = {};
  final List<String> requested = [];

  /// Addresses released ahead of their request answer at once.
  final Set<String> _open = {};

  Completer<void> _gate(String url) => _gates.putIfAbsent(url, Completer.new);

  void release(String url) {
    _open.add(url);
    final gate = _gate(url);
    if (!gate.isCompleted) gate.complete();
  }

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    requested.add(address);
    await _gate(address).future;
    final content = files[address];
    if (content == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    return RemoteResponse(
      status: 200,
      bytes: switch (content) {
        final Uint8List bytes => bytes,
        final String text => Uint8List.fromList(utf8.encode(text)),
        _ => Uint8List(0),
      },
      url: address,
      // A module is refused unless it is sent as JavaScript, as in Chrome.
      headers: switch (address.endsWith('.js')) {
        true => const {'content-type': 'text/javascript'},
        false => const {},
      },
    );
  }
}

Future<void> _tick([int milliseconds = 20]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  late RecordingPreviewHost host;
  late _DelayedFetcher fetcher;
  late PreviewSession session;
  late int documentSwaps;

  PreviewSession open(
    Map<String, Object> files, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    fetcher = _DelayedFetcher(files);
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      blockingTimeout: timeout,
    );
    documentSwaps = 0;
    FluffyDocument? seen;
    preview.addListener(() {
      if (identical(preview.document, seen)) return;
      seen = preview.document;
      documentSwaps++;
    });
    return preview;
  }

  setUp(() => host = RecordingPreviewHost());
  tearDown(() => session.dispose());

  test('the old page stays until the stylesheet is in, then the page shows '
      'styled, once', () async {
    session = open({'https://site.example/a.css': '#p { width: 33px }'})
      ..reload('<p id="old">old</p>');
    final old = session.document;
    expect(old.byId('old'), isNot(DocumentArena.noNode));
    session.reload(
      '<link rel="stylesheet" href="/a.css"><p id="p">new</p>',
      entryPath: 'https://site.example/two.html',
    );
    expect(identical(session.document, old), isTrue);
    await _tick();
    expect(identical(session.document, old), isTrue);
    fetcher.release('https://site.example/a.css');
    await _tick();
    final shown = session.document;
    expect(identical(shown, old), isFalse);
    expect(shown.styles.styleOf(shown.byId('p')).pxOf(Prop.width), 33);
    await _tick(100);
    expect(identical(session.document, shown), isTrue);
  });

  test('the window load waits for the pictures, loaded or failed', () async {
    session = open({})
      ..reload(
        '<img src="i.png"><img loading="lazy" src="lazy.png">'
        '<script>addEventListener("load", function () {'
        ' console.log("loaded " + document.readyState) })</script>',
      );
    await _tick();
    expect(host.consoleLines, isNot(contains('loaded complete')));
    fetcher.release('https://site.example/i.png');
    await _tick();
    expect(host.consoleLines, contains('loaded complete'));
  });

  test('a picture tells script its natural size once it has loaded, and '
      'that it is complete once it has loaded or failed', () async {
    session =
        open({
          // A name of its own: a picture decoded once is shared by later pages.
          'https://site.example/natural.png': encodePng(
            Uint8List(3 * 2 * 4),
            3,
            2,
          ),
        })..reload(
          '<img id="a" src="natural.png"><img id="b" src="gone.png">'
          '<script>function state(id) { var i = document.getElementById(id);'
          ' return i.complete + " " + i.naturalWidth + "x" + i.naturalHeight }'
          ' console.log("before " + state("a") + " " + state("b"));'
          ' addEventListener("load", function () {'
          ' console.log("after " + state("a") + " " + state("b")) })</script>',
        );
    await _tick();
    expect(host.consoleLines, contains('before false 0x0 false 0x0'));
    fetcher
      ..release('https://site.example/natural.png')
      ..release('https://site.example/gone.png');
    for (var round = 0; round < 10; round++) {
      await _tick();
    }
    expect(host.consoleLines, contains('after true 3x2 true 0x0'));
  });

  test('a page without files to wait for shows at once', () {
    session = open({})..reload('<p id="p">x</p>');
    expect(session.document.byId('p'), isNot(DocumentArena.noNode));
  });

  test('an @import chain is waited for as a whole', () async {
    session = open({
      'https://site.example/main.css': '@import "base.css"; p { color: red }',
      'https://site.example/base.css': '#p { width: 41px }',
    })..reload('<link rel="stylesheet" href="main.css"><p id="p">x</p>');
    final blank = session.document;
    fetcher.release('https://site.example/main.css');
    await _tick();
    // The import is known only now; the page still waits for it.
    expect(fetcher.requested, contains('https://site.example/base.css'));
    expect(identical(session.document, blank), isTrue);
    fetcher.release('https://site.example/base.css');
    await _tick();
    final shown = session.document;
    expect(shown.styles.styleOf(shown.byId('p')).pxOf(Prop.width), 41);
  });

  test('every file is requested at once, before any arrives', () {
    session = open({})
      ..reload(
        '<link rel="stylesheet" href="a.css"><link rel="stylesheet" href="b.css">'
        '<link rel="preload" as="font" href="f.woff2">'
        '<script src="s.js"></script><script defer src="d.js"></script>'
        '<img src="i.png"><img loading="lazy" src="lazy.png">',
      );
    expect(
      fetcher.requested,
      unorderedEquals([
        'https://site.example/a.css',
        'https://site.example/b.css',
        'https://site.example/f.woff2',
        'https://site.example/s.js',
        'https://site.example/d.js',
        'https://site.example/i.png',
      ]),
    );
  });

  test('pictures download a few at a time in document order, and a '
      'stylesheet never waits behind them', () async {
    final pictures = [
      for (var index = 0; index < 60; index++)
        'https://site.example/$index.png',
    ];
    session = open({})
      ..reload(
        '${[for (var index = 0; index < 60; index++) '<img src="$index.png">'].join()}'
        '<link rel="stylesheet" href="late.css">',
      );
    expect(fetcher.requested, contains('https://site.example/late.css'));
    final firstBatch = fetcher.requested.where(pictures.contains).toList();
    expect(firstBatch, pictures.take(32));
    for (final picture in pictures) {
      fetcher.release(picture);
      await _tick(0);
    }
    await _tick();
    expect(
      fetcher.requested.where(pictures.contains).toList(),
      pictures,
    );
  });

  test('a new page does not queue its pictures behind the last one\'s', () {
    session = open({})
      ..reload(
        [
          for (var index = 0; index < 20; index++) '<img src="$index.png">',
        ].join(),
      )
      ..reload(
        '<img src="next.png">',
        entryPath: 'https://site.example/next.html',
      );
    expect(fetcher.requested, contains('https://site.example/next.png'));
  });

  test('a failed stylesheet does not hold the page back', () async {
    session = open({})
      ..reload('<link rel="stylesheet" href="gone.css"><p id="p">x</p>');
    fetcher.release('https://site.example/gone.css');
    await _tick();
    expect(session.document.byId('p'), isNot(DocumentArena.noNode));
  });

  test('a sheet for print is not even fetched', () async {
    session = open({'https://site.example/p.css': '#p { width: 5px }'})
      ..reload(
        '<link rel="stylesheet" media="print" href="p.css"><p id="p">x</p>',
      );
    expect(session.document.byId('p'), isNot(DocumentArena.noNode));
    expect(fetcher.requested, isNot(contains('https://site.example/p.css')));
  });

  test('a stylesheet that is too slow shows the page without it, and is '
      'added when it comes', () async {
    session =
        open({
          'https://site.example/slow.css': '#p { width: 61px }',
        }, timeout: const Duration(milliseconds: 60))..reload(
          '<link rel="stylesheet" href="slow.css"><p id="p">x</p>'
          '<script>console.log("ran")</script>',
        );
    await _tick(150);
    final milestones = <LoadMilestone>[];
    session.onLoadMilestone = milestones.add;
    final shown = session.document;
    expect(shown.byId('p'), isNot(DocumentArena.noNode));
    expect(shown.styles.styleOf(shown.byId('p')).pxOf(Prop.width), isNot(61));
    fetcher.release('https://site.example/slow.css');
    await _tick(60);
    expect(identical(session.document, shown), isTrue);
    expect(shown.styles.styleOf(shown.byId('p')).pxOf(Prop.width), 61);
    expect(host.consoleLines.where((line) => line == 'ran'), hasLength(1));
    // The load waited only for the sheet, and ends once it is applied.
    expect(milestones, contains(LoadMilestone.settled));
  });

  test('scripts run once however many files arrive afterwards', () async {
    session =
        open({
          'https://site.example/a.css': 'p { color: red }',
          'https://site.example/late.css': 'p { color: blue }',
          'https://site.example/late.png': encodePng(Uint8List(16 * 4), 4, 4),
        })..reload(
          '<link rel="stylesheet" href="a.css">'
          '<link rel="stylesheet" media="(min-width: 1px)" href="late.css">'
          '<p id="p">x</p><img src="late.png" width="4" height="4">'
          '<script>console.log("ran")</script>',
        );
    fetcher.release('https://site.example/a.css');
    await _tick();
    fetcher.release('https://site.example/late.png');
    await _tick();
    fetcher.release('https://site.example/late.css');
    await _tick(200);
    expect(host.consoleLines.where((line) => line == 'ran'), hasLength(1));
    expect(documentSwaps, 1);
  });

  group('scripts', () {
    test(
      'a script in <head> holds the page back, a body script does not',
      () async {
        session =
            open({
              'https://site.example/head.js': 'console.log("head")',
              'https://site.example/body.js': 'console.log("body")',
            })..reload(
              '<head><script src="head.js"></script></head>'
              '<body><p id="p">x</p><script src="body.js"></script></body>',
            );
        expect(documentSwaps, 0);
        fetcher.release('https://site.example/head.js');
        await _tick();
        expect(documentSwaps, 1);
        expect(host.consoleLines, ['head']);
        fetcher.release('https://site.example/body.js');
        await _tick();
        expect(host.consoleLines, ['head', 'body']);
        expect(documentSwaps, 1);
      },
    );

    test(
      'defer scripts run in document order before DOMContentLoaded',
      () async {
        session =
            open({
              'https://site.example/one.js': 'console.log("one")',
              'https://site.example/two.js': 'console.log("two")',
              'https://site.example/sync.js': 'console.log("sync")',
            })..reload(
              '<script defer src="one.js"></script>'
              '<script defer src="two.js"></script>'
              '<script src="sync.js"></script>'
              '<script>document.addEventListener("DOMContentLoaded",'
              '()=>console.log("dcl"))</script>',
            );
        fetcher
          ..release('https://site.example/two.js')
          ..release('https://site.example/sync.js');
        await _tick();
        expect(host.consoleLines, ['sync']);
        fetcher.release('https://site.example/one.js');
        await _tick();
        expect(host.consoleLines, ['sync', 'one', 'two', 'dcl']);
      },
    );

    test('a module that imports another waits for it', () async {
      session = open({
        'https://site.example/m/main.js':
            'import {v} from "./dep.js"; console.log("main " + v)',
        'https://site.example/m/dep.js': 'export const v = 7',
      })..reload('<script type="module" src="m/main.js"></script>');
      fetcher.release('https://site.example/m/main.js');
      await _tick();
      expect(host.consoleLines, isEmpty);
      fetcher.release('https://site.example/m/dep.js');
      await _tick();
      expect(host.consoleLines, ['main 7']);
    });

    test('a script that adds a script loads it without a reload', () async {
      session =
          open({
            'https://site.example/more.js': 'console.log("more")',
          })..reload(
            '<script>var s=document.createElement("script");s.src="more.js";'
            'document.head.appendChild(s);console.log("first")</script>',
          );
      expect(host.consoleLines, ['first']);
      fetcher.release('https://site.example/more.js');
      await _tick();
      expect(host.consoleLines, ['first', 'more']);
      expect(documentSwaps, 1);
    });
  });

  group('web fonts', () {
    test('only a font something is styled with is fetched', () async {
      session =
          open({
            'https://site.example/used.woff2': Uint8List(8),
            'https://site.example/unused.woff2': Uint8List(8),
          })..reload(
            '<style>@font-face { font-family: Used; src: url(used.woff2) }'
            '@font-face { font-family: Unused; src: url(unused.woff2) }'
            'p { font-family: Used, serif }</style><p>text</p>',
          );
      fetcher
        ..release('https://site.example/used.woff2')
        ..release('https://site.example/unused.woff2');
      await _tick(60);
      expect(fetcher.requested, contains('https://site.example/used.woff2'));
      expect(
        fetcher.requested,
        isNot(contains('https://site.example/unused.woff2')),
      );
    });

    test('a font a script starts using is fetched once it shows', () async {
      session =
          open({
            'https://site.example/later.woff2': Uint8List(8),
          })..reload(
            '<style>@font-face { font-family: Later; src: url(later.woff2) }'
            '.x { font-family: Later }</style><p id="p">text</p>'
            '<script>document.getElementById("p").className = "x"</script>',
          );
      session.document.pump(400, 300);
      // The first paint is where the page checks again.
      session.document.markPainted();
      await _tick(40);
      expect(fetcher.requested, contains('https://site.example/later.woff2'));
    });
  });

  group('script engine', () {
    test('a page with nothing to run starts without one', () {
      session = open({})..reload('<p id="p">text</p>');
      expect(session.document.scripts, isNull);
    });

    test('asking for it builds it, and scripts then run', () {
      session = open({})..reload('<p id="p">text</p>');
      final runtime = session.runtime;
      expect(runtime, isNotNull);
      expect(session.document.scripts, same(runtime));
      runtime?.runScript(
        'console.log("late " + document.getElementById("p").tagName)',
      );
      expect(host.consoleLines, ['late P']);
    });

    test('a script element or a handler that more than input runs brings '
        'it at once', () {
      session = open({})..reload('<script>console.log(1)</script>');
      expect(session.document.scripts, isNotNull);
      session.reload('<body onload="x()"><p>b</p></body>');
      expect(session.document.scripts, isNotNull);
    });

    test('input handlers alone build it on the first event that meets one, '
        'which runs the handler', () {
      session = open({})
        ..reload(
          '<p id="p">text</p>'
          '<button id="b" onclick="console.log(\'clicked \' + this.id)">'
          '<span id="s">b</span></button>',
        );
      session.document.pump(400, 300);
      expect(session.document.scripts, isNull);
      final interaction = InteractionController(session.document);
      session.attachInteraction(interaction);
      interaction.clickNode(session.document.byId('p'));
      expect(session.document.scripts, isNull);
      interaction.clickNode(session.document.byId('s'));
      expect(session.document.scripts, isNotNull);
      expect(host.consoleLines, ['clicked b']);
    });
  });

  test('stopping shows the page with what has arrived', () async {
    session = open({})
      ..reload('<link rel="stylesheet" href="slow.css"><p id="p">x</p>');
    expect(session.document.byId('p'), DocumentArena.noNode);
    session.stopWaiting();
    expect(session.document.byId('p'), isNot(DocumentArena.noNode));
    session.stopWaiting();
    expect(documentSwaps, 1);
  });

  group('navigation', () {
    test('a new page does not keep the files of the last one', () async {
      session = open({'https://site.example/a.css': 'p { color: red }'})
        ..reload(
          '<link rel="stylesheet" href="a.css"><p>x</p>',
          entryPath: 'https://site.example/one.html',
        );
      fetcher.release('https://site.example/a.css');
      await _tick();
      fetcher.requested.clear();
      session.reload(
        '<link rel="stylesheet" href="a.css"><p>y</p>',
        entryPath: 'https://site.example/two.html',
      );
      expect(fetcher.requested, ['https://site.example/a.css']);
    });

    test('a reload of the same text keeps the files it has', () async {
      session = open({'https://site.example/a.css': 'p { color: red }'})
        ..reload('<link rel="stylesheet" href="a.css"><p>x</p>');
      fetcher.release('https://site.example/a.css');
      await _tick();
      fetcher.requested.clear();
      session.reload('<link rel="stylesheet" href="a.css"><p>x</p>');
      expect(fetcher.requested, isEmpty);
    });

    test('a page replaced while it waits never shows', () async {
      session = open({})
        ..reload(
          '<link rel="stylesheet" href="slow.css"><p id="first">1</p>',
          entryPath: 'https://site.example/one.html',
        )
        ..reload(
          '<p id="second">2</p>',
          entryPath: 'https://site.example/two.html',
        );
      fetcher.release('https://site.example/slow.css');
      await _tick(50);
      expect(session.document.byId('first'), DocumentArena.noNode);
      expect(session.document.byId('second'), isNot(DocumentArena.noNode));
      expect(documentSwaps, 1);
    });
  });

  testWidgets('a load reports its milestones in order', (tester) async {
    session = open({
      'https://site.example/a.css': 'p { color: red }',
      'https://site.example/s.js': 'console.log("s")',
    });
    final milestones = <LoadMilestone>[];
    session.onLoadMilestone = milestones.add;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: HtmlPreviewView(session: session),
      ),
    );
    await tester.runAsync(() async {
      session.reload(
        '<link rel="stylesheet" href="a.css"><p>text</p>'
        '<script src="s.js"></script>',
      );
      expect(milestones, [LoadMilestone.started]);
      await _tick(30);
      fetcher.release('https://site.example/a.css');
      await _tick(40);
    });
    expect(milestones, [LoadMilestone.started, LoadMilestone.committed]);
    await tester.pump();
    expect(milestones.last, LoadMilestone.firstPaint);
    await tester.runAsync(() async {
      fetcher.release('https://site.example/s.js');
      await _tick(40);
    });
    expect(milestones.last, LoadMilestone.settled);
  });

  test('loading the same page again and again stays quick', () {
    session = open({});
    final html =
        '<style>p{margin:0}</style>${List.filled(500, '<p>text <b>bold</b></p>').join()}';
    for (var warm = 0; warm < 3; warm++) {
      session.reload(html);
    }
    final watch = Stopwatch()..start();
    for (var run = 0; run < 5; run++) {
      session.reload(html);
      session.document.pump(800, 600);
    }
    expect(watch.elapsedMilliseconds / 5, lessThan(120));
  });
}
