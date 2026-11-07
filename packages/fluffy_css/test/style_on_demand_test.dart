import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _css = '''
:root { --gap: 3px }
.card { padding-left: var(--gap); --tone: #00aa00 }
.card .title { color: var(--tone) }
.card:has(.hot) .title { margin-left: 5px }
.item + .item { margin-top: 2px }
.item:nth-child(3n) { padding-top: 4px }
.badge::before { content: "*"; color: red }
.pinned { position: fixed; top: 0 }
.gone { display: none }
.lift { margin-top: -10px }
ul > li:last-child { padding-bottom: 6px }
''';

String _page(int cards) {
  final out = StringBuffer('<html><body><header class="top">head</header>');
  for (var index = 0; index < cards; index++) {
    out.write(
      '<section class="card" id="c$index"><h2 class="title">T$index</h2>'
      '<ul><li class="item">a</li><li class="item badge">b</li>'
      '<li class="item${switch (index % 7) {
        0 => ' hot',
        _ => '',
      }}">c</li></ul>'
      '<p class="${switch (index % 5) {
        0 => 'pinned',
        1 => 'gone',
        2 => 'lift',
        _ => 'plain',
      }}">x</p></section>',
    );
  }
  out.write('</body></html>');
  return out.toString();
}

({DocumentArena arena, StyleEngine engine, int parsed}) _open(
  String html, {
  required bool onDemand,
}) {
  final arena = DocumentArena(AtomTable());
  HtmlParser(arena).parse(StringSourceText(html));
  final parsed = arena.length;
  final engine = StyleEngine(arena)
    ..styleOnDemand = onDemand
    ..addAuthorSheet(_css)
    ..resolveAll();
  return (arena: arena, engine: engine, parsed: parsed);
}

/// Every element's style, read in a shuffled order so styling on demand
/// meets elements before their neighbours.
List<String> _lanes(
  StyleEngine engine,
  DocumentArena arena,
  int parsed, {
  int seed = 1,
}) {
  final order = [for (var node = 0; node < parsed; node++) node]
    ..shuffle(Random(seed));
  String lanes(ComputedStyle style) => [
    for (var prop = 0; prop < Prop.count; prop++)
      '${style.kindOf(prop)}:${style.numberOf(prop)}:${style.pxOf(prop)}',
  ].join(',');
  final read = <int, String>{};
  for (final node in order) {
    if (!arena.isElement(node) && arena.tagAtom[node] != Atoms.text) continue;
    read[node] = lanes(engine.styleOf(node));
  }
  // Generated boxes are made as their elements are styled, so they are
  // compared through their element.
  for (final node in read.keys.toList()) {
    if (!arena.isElement(node)) continue;
    final box = arena.pseudoOf(node, before: true);
    if (box == DocumentArena.noNode) continue;
    read[node] = '${read[node]} before ${lanes(engine.styleOf(box))}';
  }
  return [
    for (final node in read.keys.toList()..sort()) '$node ${read[node]}',
  ];
}

void main() {
  group('styles wait until something reads them', () {
    test('a :has() answer worked out for one element styled when read is '
        'not kept past a change to the tree', () {
      final rows = [
        for (var index = 0; index < 900; index++) '<p>$index</p>',
      ].join();
      final html =
          '<html><body>$rows<section class="card"><b class="t">a</b>'
          '<i id="flag">f</i><b class="t" id="second">b</b></section>'
          '</body></html>';
      final arena = DocumentArena(AtomTable());
      HtmlParser(arena).parse(StringSourceText(html));
      final engine = StyleEngine(arena)
        ..styleOnDemand = true
        ..onDemandBudget = 50
        ..addAuthorSheet('.card:has(.hot) .t { margin-left: 5px }')
        ..resolveAll();
      final second = arena.elementById(arena.atoms.intern('second'));
      final first = arena.prevSiblingIdx[arena.prevSiblingIdx[second]];
      expect(engine.hasStyle(first), isFalse);
      expect(engine.styleOf(first).pxOf(Prop.marginLeft), 0);
      final flag = arena.elementById(arena.atoms.intern('flag'));
      arena.setAttribute(flag, Atoms.classAttr, 'hot');
      // A read restyles what waits as far as the element, then styles it.
      engine.restyleThrough(second);
      expect(engine.styleOf(second).pxOf(Prop.marginLeft), 5);
      engine.resolveDirty();
      expect(engine.styleOf(first).pxOf(Prop.marginLeft), 5);
    });

    test('the first pass styles the top and reads give every style', () {
      final html = _page(400);
      final eager = _open(html, onDemand: false);
      final lazy = _open(html, onDemand: true);
      expect(
        lazy.engine.stats.nodesStyled,
        lessThan(eager.engine.stats.nodesStyled ~/ 2),
      );
      final parsed = eager.parsed;
      expect(
        _lanes(lazy.engine, lazy.arena, parsed),
        _lanes(eager.engine, eager.arena, parsed),
      );
    });

    test('a long page read out of order keeps a bounded set of frontiers '
        'and gives every style', () {
      final html = _page(6000);
      final eager = _open(html, onDemand: false);
      final lazy = _open(html, onDemand: true);
      final arena = lazy.arena;
      final order = [
        for (var node = 0; node < lazy.parsed; node++)
          if (arena.isElement(node)) node,
      ]..shuffle(Random(3));
      var most = 0;
      for (final node in order.take(order.length ~/ 2)) {
        lazy.engine.styleOf(node);
        most = max(most, lazy.engine.frontierCount);
      }
      expect(most, lessThanOrEqualTo(8192));
      expect(
        _lanes(lazy.engine, arena, lazy.parsed, seed: 5),
        _lanes(eager.engine, eager.arena, eager.parsed, seed: 5),
      );
    });

    test('what a parse still running adds after the first pass waits too, '
        'and reads give every style', () {
      final html = _page(400);
      // Before the first card, so no generated box sits between the nodes
      // of the two pieces.
      final cut = html.indexOf('<section class="card" id="c0"');
      final bytes = utf8.encode(html);
      final head = utf8.encode(html.substring(0, cut)).length;
      ({DocumentArena arena, StyleEngine engine}) stream({
        required bool onDemand,
      }) {
        final parse = HtmlStreamParse(Utf8ChunkDecoder());
        final arena = DocumentArena(AtomTable.fromShared());
        final streamed = StreamedHtml(arena, quirksMode: true);
        void take(ParsedChunk? chunk) {
          if (chunk == null) return;
          streamed.receive(chunk);
          while (streamed.hasWaitingNodes) {
            streamed.advance();
          }
        }

        take(parse.add(Uint8List.fromList(bytes.sublist(0, head))));
        final engine = StyleEngine(arena)
          ..styleOnDemand = onDemand
          ..addAuthorSheet(_css)
          ..resolveAll();
        final first = arena.length;
        take(parse.add(Uint8List.fromList(bytes.sublist(head))));
        take(parse.close());
        engine
          ..parsedFrom(first)
          ..resolveDirty();
        return (arena: arena, engine: engine);
      }

      final lazy = stream(onDemand: true);
      final eager = stream(onDemand: false);
      expect(
        lazy.engine.stats.nodesStyled,
        lessThan(eager.engine.stats.nodesStyled ~/ 2),
      );
      final parsed = eager.arena.length;
      expect(
        _lanes(lazy.engine, lazy.arena, parsed),
        _lanes(eager.engine, eager.arena, parsed),
      );
    });

    test('elements an estimate cannot guess do not wait', () {
      final lazy = _open(_page(400), onDemand: true);
      final arena = lazy.arena;
      final engine = lazy.engine;
      int byId(String id) => arena.elementById(arena.atoms.intern(id));
      final paragraph = arena.lastChildIdx[byId('c390')];
      expect(engine.waitsUnstyled(paragraph), isFalse, reason: 'pinned');
      final lifted = arena.lastChildIdx[byId('c392')];
      expect(engine.waitsUnstyled(lifted), isFalse, reason: 'lift');
      final plain = arena.lastChildIdx[byId('c393')];
      expect(engine.waitsUnstyled(plain), isTrue);
      expect(engine.isBlockTag(arena.tagAtom[plain]), isTrue);
    });

    test('a rule for every element that stops its animations keeps none '
        'from waiting', () {
      // As github.com/pricing's sheet stops every animation for readers who
      // ask for less motion.
      const sheets = [
        '@media (prefers-reduced-motion: reduce) { *, :before, :after { '
            'scroll-behavior: auto !important; transition: none !important; '
            'animation: none !important } }',
        '* { animation-name: none, none }',
      ];
      for (final sheet in sheets) {
        final rows = [
          for (var index = 0; index < 900; index++) '<p>$index</p>',
        ].join();
        final arena = DocumentArena(AtomTable());
        HtmlParser(
          arena,
        ).parse(StringSourceText('<html><body>$rows<p id="last">end</p>'));
        final engine = StyleEngine(arena)
          ..styleOnDemand = true
          ..onDemandBudget = 50
          ..addAuthorSheet('$sheet p { color: red }')
          ..resolveAll();
        final last = arena.elementById(arena.atoms.intern('last'));
        expect(engine.hasStyle(last), isFalse, reason: sheet);
        expect(engine.waitsUnstyled(last), isTrue, reason: sheet);
      }
      // An animation that runs still keeps every element from waiting.
      final arena = DocumentArena(AtomTable());
      HtmlParser(arena).parse(const StringSourceText('<p id="last">end</p>'));
      final engine = StyleEngine(arena)
        ..styleOnDemand = true
        ..addAuthorSheet('* { animation: none, spin 1s }')
        ..resolveAll();
      final last = arena.elementById(arena.atoms.intern('last'));
      expect(engine.waitsUnstyled(last), isFalse);
    });

    test('a :host rule a shadow tree brings keeps only the hosts from '
        'waiting', () {
      final rows = [
        for (var index = 0; index < 900; index++) '<p>$index</p>',
      ].join();
      final html =
          '<html><body><div id="host"><template shadowrootmode="open">'
          '<style>:host { display: none }</style><p>in</p></template></div>'
          '$rows<div id="late"><template shadowrootmode="open"><p>x</p>'
          '</template></div><p id="last">end</p></body></html>';
      final arena = DocumentArena(AtomTable());
      HtmlParser(arena).parse(StringSourceText(html));
      arena.shadow.adoptDeclarative(0);
      final engine = StyleEngine(arena)
        ..styleOnDemand = true
        ..onDemandBudget = 50
        ..addAuthorSheet(':host { display: none } p { color: red }')
        ..resolveAll();
      int byId(String id) => arena.elementById(arena.atoms.intern(id));
      expect(engine.hasStyle(byId('last')), isFalse);
      expect(engine.waitsUnstyled(byId('last')), isTrue);
      expect(engine.waitsUnstyled(byId('late')), isFalse);
    });

    test('elements that wait get their generated boxes ahead', () {
      final lazy = _open(_page(400), onDemand: true);
      final arena = lazy.arena;
      final engine = lazy.engine;
      final card = arena.elementById(arena.atoms.intern('c380'));
      final list = arena.nextSiblingIdx[arena.firstChildIdx[card]];
      final badge = arena.nextSiblingIdx[arena.firstChildIdx[list]];
      final plain = arena.firstChildIdx[list];
      expect(engine.hasStyle(badge), isFalse);
      final box = arena.pseudoOf(badge, before: true);
      expect(box, isNot(DocumentArena.noNode));
      expect(arena.pseudoOf(plain, before: true), DocumentArena.noNode);
      // Styled under layout, the box made ahead is filled in place.
      engine.holdNewBoxes = true;
      engine.styleOf(badge);
      engine.holdNewBoxes = false;
      expect(arena.pseudoOf(badge, before: true), box);
      expect(arena.textContent(box), '*');
      expect(engine.styleOf(box).color, 0xFFFF0000);
      expect(engine.flushHeldBoxes(), isEmpty);
    });

    test('edits while elements wait give the styles a fresh pass gives', () {
      final html = _page(300);
      final lazy = _open(html, onDemand: true);
      final arena = lazy.arena;
      final engine = lazy.engine;
      final random = Random(7);
      final added = <int>[];
      const classAtom = Atoms.classAttr;
      for (var round = 0; round < 4; round++) {
        for (var edit = 0; edit < 30; edit++) {
          final card = arena.elementById(
            arena.atoms.intern('c${random.nextInt(300)}'),
          );
          switch (random.nextInt(3)) {
            case 0:
              arena.setAttribute(card, classAtom, switch (random.nextBool()) {
                true => 'card',
                false => 'plain',
              });
            case 1:
              final list = arena.nextSiblingIdx[arena.firstChildIdx[card]];
              final item = arena.createElement(Atoms.li);
              arena.setAttribute(item, classAtom, 'item hot badge');
              arena.appendChild(list, item);
              added.add(item);
            case 2:
              final title = arena.firstChildIdx[card];
              arena.setAttribute(title, classAtom, 'title gone');
          }
        }
        engine.resolveDirty();
        // Some reads between edits, as layout makes them.
        for (var read = 0; read < 200; read++) {
          engine.styleOf(random.nextInt(arena.length));
        }
      }
      final parsed = arena.length;
      final lanes = _lanes(engine, arena, parsed, seed: 3);
      final fresh = StyleEngine(arena)
        ..styleOnDemand = false
        ..addAuthorSheet(_css);
      arena.styleId.fillRange(0, arena.length, fresh.pool.initialId);
      fresh.resolveAll();
      expect(lanes, _lanes(fresh, arena, parsed, seed: 3));
      expect(added, isNotEmpty);
    });
  });
}
