import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

/// Rules reading names, ancestors, attributes, position and state, each
/// setting something its own so a wrong match shows in the style.
const _css = '''
.a .b { color: #010101 }
.a > .b { margin-left: 3px }
ul > li:first-child { padding-left: 5px }
li:last-child a { padding-top: 7px }
li:nth-child(2n+1) { margin-top: 11px }
li:nth-last-child(2) { margin-bottom: 13px }
a[href^='http'] { color: #020202 }
a[href]:not(.a) { padding-right: 17px }
a:not([href]) { padding-bottom: 19px }
[title~=x] { margin-right: 23px }
[data-k=one] span { margin-left: 29px }
div:has(> .d) > p { color: #030303 }
p + p { margin-top: 31px }
.c:hover span { color: #040404 }
.c:hover { color: #050505 }
a:hover, a:focus { color: #060606 }
:is(.a, .b) > span { padding-left: 37px }
span:only-child { margin-right: 41px }
li:first-of-type a:last-of-type { margin-left: 43px }
input:disabled { color: #070707 }
button:enabled { color: #080808 }
input:checked + span { color: #090909 }
.d:empty { padding-top: 47px }
div div div span { margin-bottom: 53px }
.b.c .a { margin-top: 59px }
a:has(+ span) { margin-top: 67px }
.b:has(~ .c) { margin-bottom: 71px }
li:nth-of-type(2) { padding-left: 73px }
span:nth-last-of-type(2n) { padding-right: 79px }
li::before { content: 'x' }
li:first-child::after { content: 'y' }
div:not(.a):not(.b) > p { margin-bottom: 61px }
:is(.a ul):not(:has(> li > a)) > li { padding-top: 83px }
:where(.b):has(> .d) span { margin-left: 89px }
div:has(> li > span) { margin-right: 97px }
:is(.c):has(+ .e > a) a { padding-bottom: 101px }
''';

const _tags = ['div', 'ul', 'li', 'a', 'span', 'p', 'button', 'input'];
const _classes = ['a', 'b', 'c', 'd', 'e', 'f'];

/// A random tree: [count] elements, each a child of an earlier one.
String _randomHtml(Random random, int count) {
  final parents = List<int>.filled(count, -1);
  final children = List<List<int>>.generate(count, (_) => []);
  for (var index = 1; index < count; index++) {
    final parent = random.nextInt(index);
    parents[index] = parent;
    children[parent].add(index);
  }
  final out = StringBuffer();
  void write(int index) {
    final tag = _tags[random.nextInt(_tags.length)];
    final classes = [
      for (final name in _classes)
        if (random.nextInt(4) == 0) name,
    ];
    out.write('<$tag');
    if (classes.isNotEmpty) out.write(' class="${classes.join(' ')}"');
    switch (random.nextInt(9)) {
      case 0:
        out.write(' href="http://x.test/${random.nextInt(9)}"');
      case 1:
        out.write(' href="/local"');
      case 2:
        final title = switch (random.nextBool()) {
          true => 'x y',
          false => 'z',
        };
        out.write(' title="$title"');
      case 3:
        final key = switch (random.nextBool()) {
          true => 'one',
          false => 'two',
        };
        out.write(' data-k="$key"');
      case 4:
        if (tag == 'input') out.write(' disabled');
      case 5:
        if (tag == 'input') out.write(' checked');
      case 6:
        out.write(' style="margin-left: ${1 + random.nextInt(3)}px"');
    }
    out.write('>');
    for (final child in children[index]) {
      write(child);
      if (random.nextInt(5) == 0) out.write('text');
    }
    out.write('</$tag>');
  }

  write(0);
  return out.toString();
}

final class _Engines {
  _Engines(String html, {required this.byChain}) {
    arena = DocumentArena(AtomTable());
    HtmlParser(arena).parse(StringSourceText(html));
    engine = StyleEngine(arena)
      ..matchByChain = byChain
      ..addAuthorSheet(_css)
      ..resolveAll();
  }

  final bool byChain;
  late final DocumentArena arena;
  late final StyleEngine engine;
}

void _expectSameStyles(_Engines chained, _Engines single, String when) {
  expect(chained.arena.length, single.arena.length);
  for (var node = 0; node < chained.arena.length; node++) {
    final left = chained.engine.styleOf(node);
    final right = single.engine.styleOf(node);
    if (left == right) continue;
    final differing = [
      for (var prop = 0; prop < Prop.count; prop++)
        if (left.kindOf(prop) != right.kindOf(prop) ||
            left.numberOf(prop) != right.numberOf(prop) ||
            left.pxOf(prop) != right.pxOf(prop))
          PropertyTable.infos[prop].name,
    ];
    fail(
      '$when: node $node <${chained.arena.atoms.resolve(chained.arena.tagAtom[node])}> '
      'differs in $differing',
    );
  }
}

void main() {
  group('matching once per chain agrees with matching every element', () {
    for (var seed = 1; seed <= 12; seed++) {
      test('random page, seed $seed, through edits and state changes', () {
        final random = Random(seed);
        final html = _randomHtml(random, 80 + seed * 10);
        final chained = _Engines(html, byChain: true);
        final single = _Engines(html, byChain: false);
        _expectSameStyles(chained, single, 'first pass');

        final elements = [
          for (var node = 0; node < chained.arena.length; node++)
            if (chained.arena.isElement(node)) node,
        ];
        for (var step = 0; step < 150; step++) {
          final node = elements[random.nextInt(elements.length)];
          final change = random.nextInt(6);
          final classes = [
            for (final name in _classes)
              if (random.nextBool()) name,
          ].join(' ');
          final href = switch (random.nextBool()) {
            true => 'http://y.test/',
            false => '/p',
          };
          final key = switch (random.nextBool()) {
            true => 'one',
            false => 'two',
          };
          for (final side in [chained, single]) {
            final arena = side.arena;
            switch (change) {
              case 0:
                arena.setAttribute(node, Atoms.classAttr, classes);
              case 1:
                arena.setAttribute(node, arena.atoms.intern('href'), href);
              case 2:
                arena.removeAttribute(node, arena.atoms.intern('href'));
              case 3:
                arena.stateFlags[node] ^= StateFlags.hover;
                arena.markDirty(node, DirtyFlags.style);
              case 4:
                arena.setAttribute(node, arena.atoms.intern('data-k'), key);
              case 5:
                arena.setAttribute(
                  node,
                  Atoms.style,
                  'margin-left: ${classes.length}px',
                );
            }
          }
          chained.engine.resolveDirty();
          single.engine.resolveDirty();
          _expectSameStyles(chained, single, 'seed $seed step $step');
        }
      });
    }
  });

  test('a sheet with hundreds of predicates still matches as one by one', () {
    final css = StringBuffer();
    for (var index = 0; index < 300; index++) {
      css.write('.x[data-a$index] .y { margin-left: ${index % 7}px }');
    }
    final html = StringBuffer(
      '<div class="x" data-a7><span class="y">a</span></div>',
    );
    html.write('<div class="x" data-a299><b class="y">b</b></div>');
    html.write('<div class="x"><i class="y">c</i></div>');
    final sides = [true, false].map((byChain) {
      final arena = DocumentArena(AtomTable());
      HtmlParser(arena).parse(StringSourceText(html.toString()));
      final engine = StyleEngine(arena)
        ..matchByChain = byChain
        ..addAuthorSheet(css.toString())
        ..resolveAll();
      return [
        for (var node = 0; node < arena.length; node++)
          if (arena.isElement(node)) engine.styleOf(node).pxOf(Prop.marginLeft),
      ];
    }).toList();
    expect(sides[0], sides[1]);
    // html, head, body (8px of its own), div, span, div, b, div, i: only the
    // `b` sits under data-a299, which gives 5px.
    expect(sides[0], [0, 0, 8, 0, 0, 0, 5, 0, 0]);
  });
}
