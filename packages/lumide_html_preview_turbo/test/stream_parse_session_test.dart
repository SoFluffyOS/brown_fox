import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _page = 'https://site.example/index.html';

/// Refuses inline styles that mention `refused`, and records the policies
/// the page declared.
final class _Policy implements PagePolicy {
  final List<String> declared = [];

  @override
  void declareContentSecurityPolicy(Uri page, String policy) =>
      declared.add(policy);

  @override
  void declareReferrerPolicy(Uri page, String policy) {}

  @override
  bool allowsInlineScript(Uri page, String source, {String? nonce}) => true;

  @override
  void observeViolations(Uri page, ViolationObserver? observer) {}

  @override
  bool allowsScriptAttribute(Uri page, String source) => true;

  @override
  bool allowsInlineStyle(Uri page, String source, {String? nonce}) =>
      !source.contains('refused');

  @override
  bool judgesStyleAttributes(Uri page) => false;

  @override
  bool allowsStyleAttribute(Uri page, String source) => true;

  @override
  String? evalRefusal(Uri page) => null;
}

/// Answers each request once the test releases it.
final class _GatedFetcher implements RemoteFetcher {
  _GatedFetcher(this.files);

  final Map<String, String> files;
  final Map<String, Completer<void>> _gates = {};
  final List<String> requested = [];

  Completer<void> _gate(String url) => _gates.putIfAbsent(url, Completer.new);

  void release(String url) {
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
    final text = files[address];
    return RemoteResponse(
      status: switch (text) {
        null => 404,
        _ => 200,
      },
      bytes: Uint8List.fromList(utf8.encode(text ?? '')),
      url: address,
    );
  }
}

HtmlChunkDecoder _utf8Chunks() => Utf8ChunkDecoder();

String _utf8Whole(Uint8List bytes) => utf8.decode(bytes, allowMalformed: true);

Future<void> _tick([int milliseconds = 30]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

Future<void> _until(bool Function() done) async {
  for (var attempt = 0; attempt < 400 && !done(); attempt++) {
    await _tick(5);
  }
}

/// Paragraphs enough to pass the size at which a body is parsed as it
/// arrives.
String _filler(String prefix, int count) => [
  for (var index = 0; index < count; index++)
    '<p class="f">$prefix paragraph $index with some words in it</p>',
].join();

void main() {
  late HtmlParseWorker worker;
  late RecordingPreviewHost host;
  late _GatedFetcher fetcher;
  late PreviewSession session;
  late StreamController<List<int>> body;
  final milestones = <LoadMilestone>[];

  PreviewSession open(Map<String, String> files, {PagePolicy? policy}) {
    fetcher = _GatedFetcher(files);
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      policy: policy,
      loader: TurboPageLoader(
        parseWorker: worker,
        onLoadTrace: (milestone, _) => milestones.add(milestone),
      ),
    );
    return preview;
  }

  void send(String text) => body.add(utf8.encode(text));

  void load() => session.reloadStream(
    body.stream,
    decoder: _utf8Chunks,
    decodeWhole: _utf8Whole,
    entryPath: _page,
    resetScroll: true,
  );

  setUp(() async {
    worker = await HtmlParseWorker.spawn();
    host = RecordingPreviewHost();
    body = StreamController<List<int>>();
    milestones.clear();
  });

  tearDown(() async {
    session.dispose();
    worker.close();
    await body.close();
  });

  test('the top of a page shows before the rest of it has arrived', () async {
    session = open({});
    final blank = session.document;
    load();
    send(
      '<!doctype html><html><head><title>Streamed</title>'
      '<style>#top { width: 40px }</style></head><body>'
      '<p id="top">top</p>${_filler('a', 1200)}',
    );
    await _until(() => !identical(session.document, blank));
    final shown = session.document;
    expect(shown.byId('top'), isNot(DocumentArena.noNode));
    expect(shown.byId('end'), DocumentArena.noNode);
    expect(shown.styles.styleOf(shown.byId('top')).pxOf(Prop.width), 40);
    expect(session.title, 'Streamed');
    expect(milestones, contains(LoadMilestone.committed));
    expect(milestones, isNot(contains(LoadMilestone.settled)));

    send('${_filler('b', 300)}<p id="end">end</p></body></html>');
    await body.close();
    await _until(() => session.document.byId('end') != DocumentArena.noNode);
    expect(identical(session.document, shown), isTrue);
    await _until(() => milestones.contains(LoadMilestone.settled));
    expect(milestones, contains(LoadMilestone.settled));

    final whole = FluffyDocument()
      ..loadString(
        '<!doctype html><html><head><title>Streamed</title>'
        '<style>#top { width: 40px }</style></head><body>'
        '<p id="top">top</p>${_filler('a', 1200)}${_filler('b', 300)}'
        '<p id="end">end</p></body></html>',
      );
    expect(shown.arena.length, whole.arena.length);
    expect(shown.arena.textContent(0), whole.arena.textContent(0));
    expect(shown.arena.isLinear, isTrue);
  });

  test('a stylesheet in the head is asked for as soon as it is parsed and '
      'holds the first paint', () async {
    session = open({'https://site.example/a.css': '#p { width: 33px }'});
    final blank = session.document;
    load();
    send(
      '<!doctype html><head><link rel="stylesheet" href="/a.css">'
      '<script src="/late.js" defer></script></head>'
      '<body><p id="p">x</p>${_filler('a', 1500)}',
    );
    await _until(
      () => fetcher.requested.contains('https://site.example/a.css'),
    );
    expect(fetcher.requested, contains('https://site.example/late.js'));
    await _tick();
    expect(identical(session.document, blank), isTrue);
    fetcher.release('https://site.example/a.css');
    await _until(() => !identical(session.document, blank));
    final shown = session.document;
    expect(shown.styles.styleOf(shown.byId('p')).pxOf(Prop.width), 33);
    fetcher.release('https://site.example/late.js');
    send('<p id="end">end</p>');
    await body.close();
    await _until(() => shown.byId('end') != DocumentArena.noNode);
  });

  test('scripts run as the parser reaches them and see only what is above '
      'them; deferred scripts and DOMContentLoaded wait for the end', () async {
    session = open({
      'https://site.example/held.js':
          'console.log("held sees " + document.querySelectorAll("div").length);',
      'https://site.example/deferred.js':
          'console.log("deferred sees " + '
          'document.querySelectorAll("div").length);',
    });
    final blank = session.document;
    load();
    send(
      '<!doctype html><head>'
      '<script>document.addEventListener("DOMContentLoaded", () => '
      'console.log("loaded " + document.querySelectorAll("div").length));'
      '</script><script defer src="/deferred.js"></script></head><body>'
      '<div id="a"></div><script>console.log("first sees " + '
      'document.querySelectorAll("div").length + " " + '
      'document.getElementById("b"));</script>'
      '<div id="b"></div>${_filler('a', 1500)}',
    );
    await _until(() => !identical(session.document, blank));
    await _until(() => host.consoleLines.isNotEmpty);
    expect(host.consoleLines, ['first sees 1 null']);
    send(
      '<div id="c"></div><script src="/held.js"></script>'
      '<div id="after"></div>',
    );
    await _until(
      () => session.document.byId('c') != DocumentArena.noNode,
    );
    await _tick();
    // The parser waits for the script: what comes after it is not added.
    expect(session.document.byId('after'), DocumentArena.noNode);
    fetcher.release('https://site.example/held.js');
    await _until(
      () => session.document.byId('after') != DocumentArena.noNode,
    );
    expect(host.consoleLines, ['first sees 1 null', 'held sees 3']);
    send('<div id="last"></div></body></html>');
    await body.close();
    await _tick();
    expect(host.consoleLines.length, 2);
    fetcher.release('https://site.example/deferred.js');
    await _until(() => host.consoleLines.length == 4);
    expect(host.consoleLines.sublist(2), ['deferred sees 5', 'loaded 5']);
  });

  test('a style element that arrives after the page is shown styles what is '
      'above it and below it', () async {
    session = open({});
    final blank = session.document;
    load();
    send(
      '<!doctype html><head><style>#top { width: 40px }</style></head><body>'
      '<p id="top">top</p>${_filler('a', 1500)}',
    );
    await _until(() => !identical(session.document, blank));
    final shown = session.document..pump(1280, 800, visibleBottom: 800);
    expect(shown.styles.styleOf(shown.byId('top')).pxOf(Prop.height), isNot(7));
    send(
      '<style>#top { height: 7px } #late { width: 21px }</style>'
      '<p id="late">late</p></body>',
    );
    await body.close();
    await _until(() => shown.byId('late') != DocumentArena.noNode);
    await _tick();
    shown.pump(1280, 800, visibleBottom: 800);
    expect(shown.styles.styleOf(shown.byId('top')).pxOf(Prop.height), 7);
    expect(shown.styles.styleOf(shown.byId('top')).pxOf(Prop.width), 40);
    expect(shown.styles.styleOf(shown.byId('late')).pxOf(Prop.width), 21);
  });

  test('a body that streams in fast is shown whole, once', () async {
    session = open({});
    final blank = session.document;
    var endAtFirstShow = false;
    session.addListener(() {
      final shown = session.document;
      if (identical(shown, blank) || endAtFirstShow) return;
      endAtFirstShow = shown.byId('end') != DocumentArena.noNode;
    });
    load();
    send('<!doctype html><body><p id="top">top</p>${_filler('a', 1500)}');
    await _tick(2);
    send(_filler('b', 1500));
    await _tick(2);
    send('<p id="end">end</p></body>');
    await body.close();
    await _until(() => !identical(session.document, blank));
    expect(endAtFirstShow, isTrue);
  });

  test('the head declares its policies before its files are asked for, and '
      'style elements that arrive later are judged too', () async {
    final policy = _Policy();
    session = open({
      'https://site.example/a.css': 'p { color: red }',
    }, policy: policy);
    final blank = session.document;
    load();
    send(
      '<!doctype html><head><meta http-equiv="Content-Security-Policy" '
      'content="style-src self"><link rel="stylesheet" href="/a.css">'
      '</head><body><p id="top">top</p>${_filler('a', 1500)}',
    );
    await _until(() => fetcher.requested.isNotEmpty);
    expect(policy.declared, ['style-src self']);
    fetcher.release('https://site.example/a.css');
    await _until(() => !identical(session.document, blank));
    final shown = session.document;
    send(
      '<style>/* refused */ #late { width: 21px }</style>'
      '<style>#late { height: 9px }</style><p id="late">late</p>',
    );
    await body.close();
    await _until(() => shown.byId('late') != DocumentArena.noNode);
    await _tick();
    shown.pump(1280, 800, visibleBottom: 800);
    final late = shown.styles.styleOf(shown.byId('late'));
    expect(late.pxOf(Prop.height), 9);
    expect(late.pxOf(Prop.width), isNot(21));
  });

  test('a short body that ends at once is loaded in one piece', () async {
    session = open({});
    load();
    send('<p id="small">small</p>');
    await body.close();
    await _until(() => session.document.byId('small') != DocumentArena.noNode);
    expect(session.document.byId('small'), isNot(DocumentArena.noNode));
  });

  test('a large body that is all in within a frame is parsed here in one '
      'go, without the worker', () async {
    session = open({});
    load();
    send('<!doctype html><body><p id="top">top</p>${_filler('a', 3000)}');
    send('<p id="end">end</p></body>');
    await body.close();
    await _until(() => session.document.byId('end') != DocumentArena.noNode);
    expect(session.document.byId('top'), isNot(DocumentArena.noNode));
    expect(worker.requests, 0);
    session.reloadBytes(
      Uint8List.fromList(utf8.encode('<p id="again">${_filler('b', 3000)}')),
      _utf8Whole,
    );
    await _until(
      () => session.document.byId('again') != DocumentArena.noNode,
    );
    expect(worker.requests, 0);
  });

  test('a body that trickles in is parsed as it arrives', () async {
    session = open({});
    final blank = session.document;
    load();
    send('<!doctype html><title>slow</title><body><p id="first">first</p>');
    await _until(() => !identical(session.document, blank));
    expect(session.document.byId('first'), isNot(DocumentArena.noNode));
    send('<p id="second">second</p>');
    await _until(
      () => session.document.byId('second') != DocumentArena.noNode,
    );
    await body.close();
    await _until(() => milestones.contains(LoadMilestone.settled));
  });

  test('a newer load drops the page still arriving', () async {
    session = open({});
    load();
    send('<!doctype html><body><p id="first">first</p>${_filler('a', 1500)}');
    await _tick();
    session.reload('<p id="other">other</p>');
    send('<p id="late">late</p>');
    await _tick(60);
    expect(session.document.byId('other'), isNot(DocumentArena.noNode));
    expect(session.document.byId('late'), DocumentArena.noNode);
  });
}
