import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// Rules whose subject names no tag, class or id: each sets a property of
/// its own, registered as not inherited, so the rules that matched an
/// element can be read back from it.
const _selectors = [
  ':hover',
  ':focus-visible',
  ':is(:focus, .f)',
  '[data-x]',
  '[dir=rtl] > *',
  ':checked',
  ':disabled',
  ':enabled',
  ':link',
  ':placeholder-shown',
  ':required',
  ':optional',
  ':default',
  '.a > :not([hidden]) ~ :not([hidden])',
  '.b > * + *',
  '[data-x] > :not(.c)',
  '#top > *',
  'div > :first-child',
  ':is([data-x], :hover)',
  ':where(.a, .b) ~ *',
  '.a .b ~ :not(.c)',
  ':is(.a .b, .a > .c) ~ span',
  '.c ~ * > .d',
  ':not(.a)',
  ':is(.e > :not(:last-child))',
  ':focus-within > *',
  ':hover > *',
];

String get _css {
  final out = StringBuffer();
  for (var index = 0; index < _selectors.length; index++) {
    out
      ..write('@property --r$index ')
      ..write('{ syntax: "*"; inherits: false; initial-value: 0 }\n')
      ..write('${_selectors[index]} { --r$index: 1 }\n');
  }
  return out.toString();
}

const _tags = ['div', 'span', 'p', 'a', 'input', 'button', 'ul', 'li'];
const _classes = ['a', 'b', 'c', 'd', 'e', 'f'];

String _randomHtml(Random random, int count) {
  final children = List<List<int>>.generate(count, (_) => []);
  for (var index = 1; index < count; index++) {
    children[random.nextInt(index)].add(index);
  }
  final out = StringBuffer();
  void write(int index) {
    final tag = switch (index) {
      0 => 'div',
      _ => _tags[random.nextInt(_tags.length)],
    };
    out.write('<$tag');
    if (index == 0) out.write(' id="top"');
    final classes = [
      for (final name in _classes)
        if (random.nextInt(4) == 0) name,
    ];
    if (classes.isNotEmpty) out.write(' class="${classes.join(' ')}"');
    for (final attribute in _attributes(tag)) {
      if (random.nextInt(4) == 0) out.write(' $attribute');
    }
    out.write('>');
    for (final child in children[index]) {
      write(child);
    }
    out.write('</$tag>');
  }

  write(0);
  return out.toString();
}

List<String> _attributes(String tag) => [
  'data-x="1"',
  'hidden',
  'dir="rtl"',
  if (tag == 'a') 'href="/p"',
  if (tag == 'input' || tag == 'button') 'disabled',
  if (tag == 'input') 'type="checkbox" checked',
  if (tag == 'input') 'placeholder="p"',
  if (tag == 'input') 'required',
];

/// Every element's matches read back from the style against the matcher
/// asked rule by rule.
void _expectBruteForce(StyledDocument doc, List<ComplexSelector> parsed) {
  final arena = doc.arena;
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node) || arena.tagAtom[node] == Atoms.document) {
      continue;
    }
    // The boxes pseudo-element styles live on are no part of the page.
    if (arena.atoms.resolve(arena.tagAtom[node]).startsWith('::')) continue;
    for (var index = 0; index < parsed.length; index++) {
      final expected = switch (doc.engine.matcher.matches(
        parsed[index],
        node,
      )) {
        true => '1',
        false => '0',
      };
      final actual = doc.engine.customPropertyOf(node, '--r$index');
      if (actual == expected) continue;
      fail(
        'node $node <${arena.atoms.resolve(arena.tagAtom[node])}> '
        '${_selectors[index]}: expected $expected, styled $actual',
      );
    }
  }
}

/// Matches [selector] at [node] by trying every candidate at every step,
/// with no early exit, to check the matcher's.
bool _fullSearch(
  SelectorMatcher matcher,
  ComplexSelector selector,
  int index,
  int node,
) {
  final arena = matcher.arena;
  if (!matcher.compoundMatches(selector.compounds[index], node)) return false;
  if (index == 0) return true;
  int previous(int from) {
    var cursor = arena.prevSiblingIdx[from];
    while (cursor != DocumentArena.noNode && !arena.isElement(cursor)) {
      cursor = arena.prevSiblingIdx[cursor];
    }
    return cursor;
  }

  final next = index - 1;
  switch (selector.combinators[next]) {
    case Combinator.child:
      final parent = arena.parentIdx[node];
      return parent != DocumentArena.noNode &&
          _fullSearch(matcher, selector, next, parent);
    case Combinator.descendant:
      for (
        var up = arena.parentIdx[node];
        up != DocumentArena.noNode;
        up = arena.parentIdx[up]
      ) {
        if (_fullSearch(matcher, selector, next, up)) return true;
      }
      return false;
    case Combinator.adjacent:
      final before = previous(node);
      return before != DocumentArena.noNode &&
          _fullSearch(matcher, selector, next, before);
    case Combinator.sibling:
      for (
        var before = previous(node);
        before != DocumentArena.noNode;
        before = previous(before)
      ) {
        if (_fullSearch(matcher, selector, next, before)) return true;
      }
      return false;
  }
}

void main() {
  test('the matcher\'s early exits answer as a full search does', () {
    const compounds = ['*', '.a', '.b', 'div', 'span', ':not(.c)', '[data-x]'];
    const links = [' ', ' > ', ' + ', ' ~ '];
    for (var seed = 0; seed < 4; seed++) {
      final random = Random(100 + seed);
      final doc = StyledDocument(_randomHtml(random, 120));
      final arena = doc.arena;
      final parser = SelectorParser(arena.atoms);
      for (var round = 0; round < 150; round++) {
        final out = StringBuffer(compounds[random.nextInt(compounds.length)]);
        for (var step = random.nextInt(4); step >= 0; step--) {
          out
            ..write(links[random.nextInt(links.length)])
            ..write(compounds[random.nextInt(compounds.length)]);
        }
        final selector = parser.parseList(out.toString()).single;
        final last = selector.compounds.length - 1;
        for (var node = 0; node < arena.length; node++) {
          if (!arena.isElement(node)) continue;
          final expected = _fullSearch(
            doc.engine.matcher,
            selector,
            last,
            node,
          );
          expect(
            doc.engine.matcher.matches(selector, node),
            expected,
            reason: '$out at node $node',
          );
        }
      }
    }
  });

  group('rules are filed by what their subject must carry', () {
    final atoms = AtomTable();
    final parser = SelectorParser(atoms);
    final optgroup = atoms.intern('optgroup');

    RuleIndex indexOf(String selector) {
      final sheet = StyleSheetParser(atoms).parse('$selector { color: red }');
      return RuleIndex(optgroupTag: optgroup)..add(sheet.rules.single, 2);
    }

    int name(String text) => atoms.intern(text);

    test('a state pseudo-class files it under that state', () {
      final index = indexOf(':hover');
      expect(index.universal, isEmpty);
      expect(index.byState[StateFlags.hover], hasLength(1));
      expect(index.stateMask, StateFlags.hover);
      expect(indexOf('[data-x]:focus-visible').byState.keys, [
        StateFlags.focusVisible,
      ]);
    });

    test('an attribute files it under the attribute name', () {
      final index = indexOf('[data-x]');
      expect(index.byAttribute[name('data-x')], hasLength(1));
      expect(index.attributeMask, RuleIndex.attributeBit(name('data-x')));
    });

    test('a pseudo-class only some tags take files it under those', () {
      final checked = indexOf(':checked');
      expect(checked.byTag.keys.toSet(), {Atoms.input, Atoms.option});
      expect(checked.entries.single.multiBucket, isTrue);
      expect(indexOf(':link').byTag.keys, [Atoms.a]);
      expect(indexOf(':disabled').byTag.keys, contains(optgroup));
      expect(indexOf(':root').byTag.keys, [Atoms.html]);
    });

    test(':is() and :where() file it under every alternative', () {
      final index = indexOf(':is(.a, [b], :hover)');
      expect(index.byClass.keys, [name('a')]);
      expect(index.byAttribute.keys, [name('b')]);
      expect(index.byState.keys, [StateFlags.hover]);
      expect(index.universal, isEmpty);
      expect(indexOf(':where(.a, :not(.b))').universal, hasLength(1));
    });

    test('a subject that requires nothing is filed under its parent', () {
      final spaced = indexOf('.space-y-4 > :not([hidden]) ~ :not([hidden])');
      expect(spaced.universal, isEmpty);
      expect(spaced.byParent.byClass.keys, [name('space-y-4')]);
      expect(indexOf('[dir] > *').byParent.byAttribute.keys, [name('dir')]);
      expect(indexOf('.a :not(.b)').universal, hasLength(1));
      expect(indexOf(':hover > *').universal, hasLength(1));
      expect(indexOf(':not(.a)').universal, hasLength(1));
      expect(parser.parseList('*').single.subject.tag, -1);
    });
  });

  group('rules filed by predicate match as the matcher answers', () {
    final css = _css;
    for (var seed = 0; seed < 6; seed++) {
      test('seed $seed, after attribute, class and state changes', () {
        final random = Random(seed);
        final doc = StyledDocument(_randomHtml(random, 90), extraCss: css);
        final arena = doc.arena;
        final parsed = [
          for (final selector in _selectors)
            SelectorParser(arena.atoms).parseList(selector).single,
        ];
        _expectBruteForce(doc, parsed);
        final elements = [
          for (var node = 0; node < arena.length; node++)
            if (arena.isElement(node) && arena.tagAtom[node] != Atoms.document)
              node,
        ];
        final names = [
          for (final attribute in ['data-x', 'hidden', 'dir', 'disabled'])
            arena.atoms.intern(attribute),
        ];
        for (var step = 0; step < 40; step++) {
          final node = elements[random.nextInt(elements.length)];
          switch (random.nextInt(4)) {
            case 0:
              final classes = [
                for (final name in _classes)
                  if (random.nextBool()) name,
              ];
              arena.setAttribute(node, Atoms.classAttr, classes.join(' '));
            case 1:
              final attribute = names[random.nextInt(names.length)];
              switch (arena.hasAttribute(node, attribute)) {
                case true:
                  arena.removeAttribute(node, attribute);
                case false:
                  arena.setAttribute(node, attribute, 'rtl');
              }
            case 2:
              // As the pointer does: the element and its ancestors.
              var cursor = node;
              while (cursor != DocumentArena.noNode &&
                  arena.isElement(cursor)) {
                arena.stateFlags[cursor] ^= StateFlags.hover;
                arena.markDirty(cursor, DirtyFlags.style);
                cursor = arena.parentIdx[cursor];
              }
            case 3:
              arena.stateFlags[node] ^=
                  StateFlags.focus | StateFlags.focusVisible;
              arena.markDirty(node, DirtyFlags.style);
              var cursor = node;
              while (cursor != DocumentArena.noNode &&
                  arena.isElement(cursor)) {
                arena.stateFlags[cursor] ^= StateFlags.focusWithin;
                arena.markDirty(cursor, DirtyFlags.style);
                cursor = arena.parentIdx[cursor];
              }
          }
          doc.engine.resolveDirty();
          _expectBruteForce(doc, parsed);
        }
      });
    }
  });

  group('sibling links fail early', () {
    test('a subject under a parent without the class is not walked', () {
      final rows = List.filled(400, '<p>row</p>').join();
      final doc = StyledDocument(
        '<div id="host">$rows</div><div class="space-y-4">$rows</div>',
        extraCss:
            '.space-y-4 > :not([hidden]) ~ :not([hidden]) '
            '{ padding-top: 16px }',
      );
      final host = doc.byId('host');
      final plain = doc.arena.lastChildIdx[host];
      final spaced = doc.arena.lastChildIdx[doc.arena.nextSiblingIdx[host]];
      expect(doc.styleOf(plain).pxOf(Prop.paddingTop), 0);
      expect(doc.styleOf(spaced).pxOf(Prop.paddingTop), 16);
      doc.engine.stats.reset();
      doc.engine.resolveAll();
      // Only the children of `.space-y-4` try the rule.
      expect(doc.engine.stats.candidates, lessThan(410));
    });

    test('hiding a sibling restyles the ones after it', () {
      final doc = StyledDocument(
        '<div class="space-y-4"><p id="one">a</p><p id="two">b</p></div>',
        extraCss:
            '.space-y-4 > :not([hidden]) ~ :not([hidden]) '
            '{ padding-top: 16px }',
      );
      expect(doc.styleOfId('two').pxOf(Prop.paddingTop), 16);
      final hidden = doc.arena.atoms.intern('hidden');
      doc.arena.setAttribute(doc.byId('one'), hidden, '');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('two').pxOf(Prop.paddingTop), 0);
      doc.arena.removeAttribute(doc.byId('one'), hidden);
      doc.engine.resolveDirty();
      expect(doc.styleOfId('two').pxOf(Prop.paddingTop), 16);
      // The parent losing its class restyles the children filed under it.
      final parent = doc.arena.parentIdx[doc.byId('two')];
      doc.arena.setAttribute(parent, Atoms.classAttr, 'other');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('two').pxOf(Prop.paddingTop), 0);
    });
  });
}
