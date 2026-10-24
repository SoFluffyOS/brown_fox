import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html/testing/tree_dump.dart';
import 'package:test/test.dart';

const _page = '''
<!doctype html>
<html><head><title>T</title><style>p { color: red }</style>
<link rel="stylesheet" href="a.css"><script src="a.js"></script></head>
<body><div id="main" class="wide tall">Fish &amp; chips
<p class="note">one<p>two</p><x-widget data-q="1"></x-widget>
<template shadowrootmode="open"><b>in</b></template></div>
<script>var a = 1;</script></body></html>
''';

String _decodeLatin1(Uint8List bytes) => latin1.decode(bytes);

String _failingDecode(Uint8List bytes) => throw const FormatException('bad');

/// What a page looks like to the engine: its tree, the ids and classes as
/// atoms, and the nodes the parse listed.
String _describe(DocumentArena arena, HtmlParseResult result) {
  final classes = [
    for (var node = 0; node < arena.length; node++)
      for (final atom in arena.classAtoms(node)) arena.atoms.resolve(atom),
  ];
  final main = arena.elementById(arena.atoms.intern('main'));
  return [
    dump(arena, result.root),
    classes.join(','),
    'main=$main',
    'styles=${result.styleNodes} scripts=${result.scriptNodes} '
        'links=${result.linkNodes} quirks=${result.quirksMode}',
    'linear=${arena.isLinear} nodes=${arena.length} attrs=${arena.attrCount}',
  ].join('\n');
}

ParsedHtml _ok(ParsedHtml? parsed) {
  if (parsed == null) fail('the worker did not parse the page');
  return parsed;
}

void main() {
  late HtmlParseWorker worker;

  setUp(() async => worker = await HtmlParseWorker.spawn());
  tearDown(() => worker.close());

  test('a page parsed on the worker is the page parsed here', () async {
    final (here, hereResult) = parseHtml(_page);
    final parsed = _ok(await worker.parse(_page));
    final arena = DocumentArena(AtomTable.fromShared());
    final result = parsed.adoptInto(arena);
    expect(_describe(arena, result), _describe(here, hereResult));
    expect(parsed.hasDeclarativeShadow, isTrue);
    expect(
      arena.textOf(
        arena.firstChildIdx[arena.elementById(
          arena.atoms.intern('main'),
        )],
      ),
      startsWith('Fish & chips'),
    );
  });

  test(
    'an arena whose table already holds other names gets its own ids',
    () async {
      final atoms = AtomTable.fromShared()
        ..intern('zz-first')
        ..intern('zz-second')
        ..intern('note');
      final arena = DocumentArena(atoms);
      final parsed = _ok(await worker.parse(_page));
      final result = parsed.adoptInto(arena);
      final (here, hereResult) = parseHtml(_page);
      expect(_describe(arena, result), _describe(here, hereResult));
      final note = atoms.lookup('note');
      final paragraphs = [
        for (var node = 0; node < arena.length; node++)
          if (arena.hasClass(node, note)) node,
      ];
      expect(paragraphs, hasLength(1));
    },
  );

  test(
    'names added to the shared table later keep the same ids on the worker',
    () async {
      await worker.parse('<p>warm</p>');
      final added = AtomTable.shared.intern('shared-added-${_page.length}');
      final atoms = AtomTable.fromShared();
      final parsed = _ok(
        await worker.parse(
          '<div class="shared-added-${_page.length} fresh-name"></div>',
        ),
      );
      expect(parsed.atomBase, AtomTable.shared.length);
      final arena = DocumentArena(atoms);
      parsed.adoptInto(arena);
      final div = [
        for (var node = 0; node < arena.length; node++)
          if (arena.tagAtom[node] == Atoms.div) node,
      ].single;
      expect(arena.classAtoms(div).first, added);
      expect(atoms.resolve(arena.classAtoms(div).last), 'fresh-name');
    },
  );

  test('bytes are decoded on the worker with the decoder given', () async {
    final bytes = Uint8List.fromList(latin1.encode('<p>café</p>'));
    final parsed = _ok(await worker.parseBytes(bytes, _decodeLatin1));
    final arena = DocumentArena(AtomTable.fromShared());
    final result = parsed.adoptInto(arena);
    expect(arena.textContent(result.root), 'café');
    expect(parsed.text, '<p>café</p>');
  });

  test('an adopted arena takes script edits and grows', () async {
    final parsed = _ok(await worker.parse('<ul><li>a</li></ul>'));
    final arena = DocumentArena(AtomTable.fromShared());
    parsed.adoptInto(arena);
    final list = [
      for (var node = 0; node < arena.length; node++)
        if (arena.tagAtom[node] == Atoms.ul) node,
    ].single;
    for (var index = 0; index < 3000; index++) {
      final item = arena.createElement(Atoms.li);
      arena
        ..appendChild(list, item)
        ..setAttribute(item, Atoms.classAttr, 'item n$index');
    }
    expect(arena.childCount(list), 3001);
    expect(
      arena.attribute(arena.lastChildIdx[list], Atoms.classAttr),
      'item n2999',
    );
  });

  test(
    'a decoder that throws gets null back, for the caller to parse',
    () async {
      expect(await worker.parseBytes(Uint8List(4), _failingDecode), isNull);
      expect(_ok(await worker.parse('<p>after</p>')).nodeCount, greaterThan(1));
    },
  );

  test(
    'a closed worker answers null, for the caller to parse itself',
    () async {
      final waiting = worker.parse(_page * 50);
      worker.close();
      expect(await waiting, isNull);
      expect(await worker.parse('<p>x</p>'), isNull);
      expect(worker.isClosed, isTrue);
    },
  );

  test('only markup worth the hop goes to the worker', () {
    expect(HtmlParseWorker.shouldParse(1000), isFalse);
    expect(HtmlParseWorker.shouldParse(HtmlParseWorker.minimumLength), isTrue);
  });
}
