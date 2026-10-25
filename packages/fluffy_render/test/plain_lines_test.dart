import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(
  String html, {
  bool plain = true,
  bool verify = false,
  FontResolver? fonts,
  String css = '',
}) {
  final document = FluffyDocument(
    fonts:
        fonts ??
        FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  // Repeated paragraphs would be answered by the script cache instead.
  document.layout.scripts.enabled = false;
  document.layout.plainLines
    ..enabled = plain
    ..verify = verify;
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  if (css.isNotEmpty) document.extraSheets.add(css);
  document.loadString(html);
  return document;
}

int _byId(FluffyDocument document, String id) {
  final arena = document.arena;
  for (var node = 0; node < arena.length; node++) {
    if (arena.isElement(node) &&
        arena.attribute(node, arena.atoms.intern('id')) == id) {
      return node;
    }
  }
  return DocumentArena.noNode;
}

/// Every element's box, as the engine laid it out.
List<String> _boxes(FluffyDocument document) {
  final arena = document.arena;
  final engine = document.layout;
  return [
    for (var node = 0; node < arena.length; node++)
      if (arena.isElement(node))
        '${arena.atoms.resolve(arena.tagAtom[node])} '
            '${engine.x(node)} ${engine.y(node)} '
            '${engine.width(node)} ${engine.height(node)}',
  ];
}

const _words = [
  'layout',
  'cascade',
  'the',
  'a',
  'paragraph',
  'of',
  'text',
  'wraps',
  'fox',
  'jumps',
  'over',
  'lazy',
  'dog.',
  'brown,',
  '(quick)',
  'the',
  'Caf\u00e9',
  'na\u00efve',
  '"quoted"',
  'it\'s',
  '42',
  'and',
  'into',
  'lines',
  'at',
  'width',
  'of',
  'words',
  'on',
];

/// Cells of numbers in boxes as wide as their content, as tables and
/// counters have.
String _numbers(int count) => [
  for (var index = 0; index < count; index++)
    '<span style="float:left;margin-right:3px">'
        '${index * 7919 % 100000}${switch (index % 3) {
          0 => '.5',
          1 => ',250',
          _ => '',
        }}</span>',
].join();

/// Words the line breaking rules may break inside.
const _breakable = ['well-known', 'and/or', 'what?really', 'x+y'];

/// Paragraphs of varied lengths; with [breakable], some words may break
/// inside.
String _paragraphs(int count, {bool breakable = false}) {
  final out = StringBuffer();
  for (var index = 0; index < count; index++) {
    final words = [
      for (var word = 0; word < 3 + index * 7 % 40; word++)
        switch (breakable && word % 5 == 2) {
          true => _breakable[(index + word) % _breakable.length],
          false => _words[(index * 5 + word * 3) % _words.length],
        },
    ];
    out.write('<p>${words.join(' ')}</p>');
  }
  return out.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('plain paragraphs lay out as their native paragraphs do', () {
    // At 400 some lines end exactly at the width, as a native line may.
    for (final width in [123.0, 233.0, 400.0, 401.0]) {
      final html = _paragraphs(120);
      final dart = _document(html, verify: true)..pump(width, 600);
      final native = _document(html, plain: false)..pump(width, 600);
      expect(_boxes(dart), _boxes(native), reason: 'at $width');
      expect(dart.layout.plainLines.answered, greaterThan(90));
      expect(dart.layout.plainLines.mismatches, 0);
    }
  });

  test('words that may break inside are left to a native paragraph', () {
    for (final width in [123.0, 233.0, 401.0]) {
      final html = _paragraphs(60, breakable: true);
      final dart = _document(html, verify: true)..pump(width, 600);
      final native = _document(html, plain: false)..pump(width, 600);
      expect(_boxes(dart), _boxes(native), reason: 'at $width');
      expect(dart.layout.plainLines.mismatches, 0);
      expect(dart.layout.plainLines.refused, greaterThan(0));
    }
  });

  test('a page of plain paragraphs builds no native paragraph', () {
    final document = _document(_paragraphs(300))..pump(301, 600);
    final engine = document.layout;
    expect(engine.plainLines.answered, greaterThan(250));
    // Only paragraphs with a line too close to call were shaped.
    expect(engine.paragraphs.length, lessThan(engine.runsLaidOut ~/ 10));
  });

  test('shrink-to-fit boxes measure plain text as native paragraphs do', () {
    const html =
        '<div style="float:left">a few words beside</div>'
        '<span style="display:inline-block">measured (in) words, here</span>'
        '<div style="display:flex"><b>one</b><i>two words</i>'
        '<span>and three more</span></div>'
        '<div style="display:grid;grid-template-columns:auto auto">'
        '<div>cell text</div><div>longer cell of text</div></div>'
        '<table><tr><td>table cell words</td><td>x</td></tr></table>';
    final dart = _document(html, verify: true)..pump(500, 600);
    final native = _document(html, plain: false)..pump(500, 600);
    expect(_boxes(dart), _boxes(native));
    expect(dart.layout.plainLines.mismatches, 0);
  });

  test('numbers are measured from their characters, not shaped', () {
    final html = _numbers(300);
    final dart = _document(html, verify: true)..pump(401, 600);
    final native = _document(html, plain: false)..pump(401, 600);
    expect(_boxes(dart), _boxes(native));
    final plain = dart.layout.plainLines;
    expect(plain.mismatches, 0);
    // One paragraph measured the number characters; no number was shaped.
    // Ahem's whole-pixel widths leave most sums just off a whole number,
    // which is left to a native paragraph; a real font answers most.
    expect(plain.wordsMeasured, 0);
    expect(plain.batches, 1);
  });

  test('styles that shape alike stay plain, others do not', () {
    final document = _document(
      '<p id="a">plain words with <a href="#">a link</a> inside</p>'
      '<p id="b">words with <b style="font-size:20px">bigger</b> ones</p>'
      '<p id="c" style="white-space:pre">kept   spaces</p>'
      '<p id="d" style="letter-spacing:2px">spaced out</p>',
    )..pump(400, 600);
    final engine = document.layout;
    int linesOf(String id) {
      final node = _byId(document, id);
      return engine.store.runs[node]?.first.plainLines ?? -1;
    }

    expect(linesOf('a'), 1);
    expect(linesOf('b'), 0);
    expect(linesOf('c'), 0);
    expect(linesOf('d'), 0);
  });

  test('a paragraph that draws otherwise is laid out again', () {
    final document = _document(_paragraphs(10))..pump(300, 600);
    final engine = document.layout;
    var stale = 0;
    engine.onLayoutStale = () => stale++;
    final run = engine.store.runs.values
        .expand((runs) => runs)
        .firstWhere((run) => run.plainLines > 0);
    run.plainLines += 1;
    engine.inline.paragraphFor(run);
    expect(stale, 1);
    expect(document.arena.dirtyFlags[run.block] & DirtyFlags.layout, isNot(0));
    expect(run.plainLines, 0);
    // The same text is shaped natively from now on.
    document.pump(300, 600);
    final again = engine.store.runs[run.block]?.first;
    expect(again?.plainLines, 0);
  });

  test('a web font that arrives forgets the widths of the fallback', () {
    final fonts = FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    );
    final document = _document(_paragraphs(20), fonts: fonts)..pump(300, 600);
    final engine = document.layout;
    final measured = engine.plainLines.wordsMeasured;
    expect(measured, greaterThan(0));
    fonts.version++;
    engine.store.invalidateAll();
    document.arena.markDirtyUp(0, DirtyFlags.layout);
    document.pump(300, 600);
    expect(engine.plainLines.wordsMeasured, greaterThan(measured));
  });

  group('with a kerned font', () {
    const path =
        '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf';
    final available = File(path).existsSync();

    setUpAll(() async {
      if (!available) return;
      final loader = FontLoader('Liberation Serif')
        ..addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      await loader.load();
    });

    FontResolver serif() => FontResolver(
      sansSerif: 'Liberation Serif',
      monospace: 'Liberation Serif',
      serif: 'Liberation Serif',
    );

    test('numbers add up as the native paragraph shapes them', () {
      final html = _numbers(200);
      final dart = _document(html, fonts: serif(), verify: true)
        ..pump(517, 600);
      final native = _document(html, fonts: serif(), plain: false)
        ..pump(517, 600);
      expect(_boxes(dart), _boxes(native));
      expect(dart.layout.plainLines.mismatches, 0);
      expect(dart.layout.plainLines.answered, greaterThan(200));
    }, skip: !available);

    test('lines break where the native paragraph breaks them', () {
      for (final css in [
        'p { font: 16px/1.6 serif }',
        'p { font: 13px serif }',
        'p { font: italic bold 15px/20px serif }',
      ]) {
        final html = _paragraphs(150);
        final dart = _document(html, fonts: serif(), verify: true, css: css)
          ..pump(517, 600);
        final native = _document(html, fonts: serif(), plain: false, css: css)
          ..pump(517, 600);
        expect(_boxes(dart), _boxes(native), reason: css);
        expect(dart.layout.plainLines.mismatches, 0, reason: css);
        expect(dart.layout.plainLines.answered, greaterThan(100));
      }
    }, skip: !available);
  });
}
