import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _page = '''
<!DOCTYPE html>
<!-- a comment -- with dashes --!>
<html lang="en"><head><meta charset="utf-8">
<title>Fish &amp; chips — café</title>
<style>p > a { content: "</div>" } /* < */</style>
<link rel="stylesheet" href="a.css"><link rel=preload as=font href="f.woff2">
<link rel="stylesheet" media="print" href="print.css">
<script>if (a < b && c > d) { x = "</scr" + "ipt>"; }</script>
<script src="head.js"></script><script src="later.js" defer></script>
</head>
<body class="home page" data-x='y > z'>
<p>one<p id="two" class=" a  b ">two &lt; three<br/>
<img src="pic.png" alt="a > b"><img src="lazy.png" loading="lazy">
<table><tr><td>cell<td>next</table>
<textarea>raw <b>not bold</b></textarea>
<![CDATA[bogus]]><?pi stuff?>
<ul><li>a<li>b</ul> 1 < 2 and </ not a tag
<script type="application/json">{"a": "<b>"}</script>
<script type="module" src="m.js"></script><script async src="a.js"></script>
<div>日本語のテキスト 😀 é</div>
<body data-late="1">
<script>var late = 1;</script><p>after</p>
</body></html>
''';

/// The tree as text: every node's tag, text, attributes and classes in
/// document order, with the lanes a walk relies on.
String _describe(DocumentArena arena, int count) {
  final lines = <String>[];
  for (var node = 0; node < count; node++) {
    final tag = arena.atoms.resolve(arena.tagAtom[node]);
    final attributes = <String>[];
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      attributes.add(
        '${arena.atoms.resolve(arena.attrName[slot])}=${arena.attributeAt(slot)}',
      );
      slot = arena.attrNext[slot];
    }
    final classes = [
      for (final atom in arena.classAtoms(node)) arena.atoms.resolve(atom),
    ];
    final text = switch (arena.isElement(node)) {
      true => '',
      false => arena.textOf(node),
    };
    lines.add(
      '$node $tag p${arena.parentIdx[node]} n${arena.nextSiblingIdx[node]} '
      'v${arena.prevSiblingIdx[node]} f${arena.firstChildIdx[node]} '
      'l${arena.lastChildIdx[node]} s${arena.subtreeSize[node]} '
      '[${arena.sourceStart[node]},${arena.sourceLength[node]},'
      '${arena.sourceEnd[node]}] '
      '${attributes.join(' ')} .${classes.join('.')} "$text"',
    );
  }
  return lines.join('\n');
}

/// Feeds [bytes] to a stream parse cut at [cuts] and builds the page from
/// its chunks, adding nodes past every script.
({DocumentArena arena, StreamedHtml streamed, List<ParsedChunk> chunks})
_stream(Uint8List bytes, List<int> cuts) {
  final parse = HtmlStreamParse(Utf8ChunkDecoder());
  final chunks = <ParsedChunk>[];
  var at = 0;
  for (final wanted in [...cuts, bytes.length]) {
    final cut = min(wanted, bytes.length);
    if (cut <= at) continue;
    if (parse.add(Uint8List.sublistView(bytes, at, cut)) case final chunk?) {
      chunks.add(chunk);
    }
    at = cut;
  }
  chunks.add(parse.close());
  final arena = DocumentArena(AtomTable.fromShared());
  final quirks = chunks.last.quirksMode ?? true;
  final streamed = StreamedHtml(arena, quirksMode: quirks);
  for (final chunk in chunks) {
    streamed.receive(chunk);
    while (streamed.hasWaitingNodes) {
      streamed.advance();
    }
  }
  return (arena: arena, streamed: streamed, chunks: chunks);
}

HtmlChunkDecoder _utf8() => Utf8ChunkDecoder();

HtmlChunkDecoder _failing() => throw const FormatException('no decoder');

String _whole(String html) {
  final arena = DocumentArena(AtomTable.fromShared());
  HtmlParser(arena).parse(StringSourceText(html));
  return _describe(arena, arena.length);
}

void main() {
  final bytes = Uint8List.fromList(utf8.encode(_page));
  final expected = _whole(_page);

  test('a page streamed in one piece is the page parsed at once', () {
    final (:arena, :streamed, chunks: _) = _stream(bytes, const []);
    expect(_describe(arena, arena.length), expected);
    expect(streamed.isComplete, isTrue);
    expect(arena.isLinear, isTrue);
  });

  test('a page cut at every byte is the page parsed at once', () {
    for (var cut = 1; cut < bytes.length; cut++) {
      final (:arena, streamed: _, chunks: _) = _stream(bytes, [cut]);
      expect(_describe(arena, arena.length), expected, reason: 'cut at $cut');
    }
  });

  test('a page cut into many small pieces is the page parsed at once', () {
    final random = Random(7);
    for (var round = 0; round < 40; round++) {
      final cuts = <int>[];
      var at = 0;
      while (at < bytes.length) {
        at += 1 + random.nextInt(24);
        cuts.add(at);
      }
      final (:arena, streamed: _, :chunks) = _stream(bytes, cuts);
      expect(_describe(arena, arena.length), expected, reason: 'round $round');
      expect(chunks.length, greaterThan(3));
    }
  });

  test('every byte on its own still builds the same page', () {
    final cuts = [for (var at = 1; at < bytes.length; at++) at];
    final (:arena, streamed: _, chunks: _) = _stream(bytes, cuts);
    expect(_describe(arena, arena.length), expected);
  });

  test('the parse result lists what a parse at once lists', () {
    final whole = DocumentArena(AtomTable.fromShared());
    final result = HtmlParser(whole).parse(const StringSourceText(_page));
    final (arena: _, :streamed, chunks: _) = _stream(bytes, const [300, 900]);
    expect(streamed.result.scriptNodes, result.scriptNodes);
    expect(streamed.result.styleNodes, result.styleNodes);
    expect(streamed.result.linkNodes, result.linkNodes);
    expect(streamed.result.quirksMode, result.quirksMode);
  });

  test('nodes stop right after each script the parser waits for', () {
    final parse = HtmlStreamParse(Utf8ChunkDecoder());
    final chunk = parse.close();
    expect(chunk.done, isTrue);
    final stream = HtmlStreamParse(Utf8ChunkDecoder());
    final first = stream.add(bytes);
    final last = stream.close();
    final arena = DocumentArena(AtomTable.fromShared());
    final streamed = StreamedHtml(arena, quirksMode: false);
    if (first != null) streamed.receive(first);
    streamed.receive(last);
    final stops = <String>[];
    while (streamed.hasWaitingNodes) {
      final (:first, :blockingScript) = streamed.advance();
      expect(first, lessThan(arena.length));
      if (blockingScript == DocumentArena.noNode) break;
      expect(arena.tagAtom[blockingScript], Atoms.script);
      // Nothing after the script and its text is in the tree yet.
      final end = blockingScript + arena.subtreeSize[blockingScript];
      expect(end, arena.length);
      stops.add(
        arena.attribute(blockingScript, Atoms.srcAttr) ??
            arena.textContent(blockingScript).substring(0, 6),
      );
    }
    expect(stops, ['if (a ', 'head.js', 'var la']);
    expect(streamed.isComplete, isTrue);
    expect(_describe(arena, arena.length), expected);
  });

  test('the scan finds files as their elements are parsed', () {
    final (arena: _, streamed: _, :chunks) = _stream(bytes, const [400]);
    final found = [
      for (final chunk in chunks)
        for (final resource in chunk.resources)
          '${resource.kind.name} ${resource.reference} '
              '${resource.destination}${resource.blocking ? ' blocking' : ''}',
    ];
    expect(found, [
      'stylesheet a.css style',
      'preload f.woff2 font',
      'script head.js script blocking',
      'script later.js script',
      'image pic.png image',
      'script m.js script',
      'script a.js script',
    ]);
    expect(chunks.first.inBody, isFalse);
    expect(chunks.last.inBody, isTrue);
  });

  test('the scan leaves out scripts a browser that runs modules skips', () {
    final page = Uint8List.fromList(
      utf8.encode(
        '<!doctype html><head>'
        '<script nomodule src="polyfills.js" defer></script>'
        '<script type="text/template" src="template.html"></script>'
        '<script type="text/javascript" src="classic.js"></script>'
        '<script type="module" src="module.js"></script>'
        '</head><body></body>',
      ),
    );
    final (arena: _, streamed: _, :chunks) = _stream(page, const []);
    final found = [
      for (final chunk in chunks)
        for (final resource in chunk.resources) resource.reference,
    ];
    expect(found, ['classic.js', 'module.js']);
  });

  test('nodes script made in between keep their place', () {
    final stream = HtmlStreamParse(Utf8ChunkDecoder());
    final head = utf8.encode('<!doctype html><body><div id="a">x</div><p>');
    final tail = utf8.encode('y</p><div id="b">z</div></body>');
    final arena = DocumentArena(AtomTable.fromShared());
    final streamed = StreamedHtml(arena, quirksMode: false);
    streamed
      ..receive(stream.add(Uint8List.fromList(head)) ?? stream.close())
      ..advance();
    final body = arena.elementById(arena.atoms.intern('a')) - 1;
    expect(arena.atoms.resolve(arena.tagAtom[body]), 'body');
    // Script adds an element at the end of the body, then the parse goes on.
    final made = arena.createElement(arena.atoms.intern('section'));
    arena.appendChild(body, made);
    streamed
      ..receive(stream.add(Uint8List.fromList(tail)) ?? stream.close())
      ..receive(stream.close())
      ..advance();
    final children = <String>[];
    var child = arena.firstChildIdx[body];
    while (child != DocumentArena.noNode) {
      children.add(arena.atoms.resolve(arena.tagAtom[child]));
      child = arena.nextSiblingIdx[child];
    }
    expect(children, ['div', 'p', 'section', 'div']);
    final paragraph = arena.nextSiblingIdx[arena.firstChildIdx[body]];
    expect(arena.textContent(paragraph), 'y');
    expect(arena.textContent(arena.elementById(arena.atoms.intern('b'))), 'z');
  });

  group('on the worker', () {
    late HtmlParseWorker worker;

    setUp(() async => worker = await HtmlParseWorker.spawn());
    tearDown(() => worker.close());

    test('a page sent in pieces comes back in chunks that build it', () async {
      final stream = worker.openStream(_utf8);
      final chunks = <ParsedChunk>[];
      final done = Completer<void>();
      stream.onChunk = (chunk) {
        chunks.add(chunk);
        if (chunk.done) done.complete();
      };
      for (var at = 0; at < bytes.length; at += 97) {
        final end = min(at + 97, bytes.length);
        stream.add(Uint8List.fromList(bytes.sublist(at, end)));
      }
      stream.close();
      await done.future.timeout(const Duration(seconds: 10));
      expect(chunks.length, greaterThan(3));
      final arena = DocumentArena(AtomTable.fromShared());
      final streamed = StreamedHtml(arena, quirksMode: false);
      for (final chunk in chunks) {
        streamed.receive(chunk);
        while (streamed.hasWaitingNodes) {
          streamed.advance();
        }
      }
      expect(streamed.isComplete, isTrue);
      expect(_describe(arena, arena.length), expected);
    });

    test('a decoder that fails ends the stream as failed', () async {
      final stream = worker.openStream(_failing);
      final failed = Completer<void>();
      stream.onFailed = failed.complete;
      stream
        ..add(Uint8List.fromList(bytes))
        ..close();
      await failed.future.timeout(const Duration(seconds: 10));
      expect(stream.hasFailed, isTrue);
    });

    test('a closed worker fails its streams', () async {
      final stream = worker.openStream(_utf8);
      final failed = Completer<void>();
      stream.onFailed = failed.complete;
      worker.close();
      await failed.future.timeout(const Duration(seconds: 10));
      expect(worker.openStream(_utf8).hasFailed, isTrue);
    });
  });
}
