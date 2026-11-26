import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  group('parsing', () {
    final parser = SelectorParser(AtomTable());

    test('computes specificity', () {
      int spec(String text) => parser.parseList(text).single.specificity;
      expect(spec('div'), 1);
      expect(spec('.a'), 1 << 10);
      expect(spec('#a'), 1 << 20);
      expect(spec('div.a#b'), (1 << 20) | (1 << 10) | 1);
      expect(spec('ul li:first-child'), (1 << 10) | 2);
      expect(spec('[type=text]'), 1 << 10);
      expect(spec(':not(.a)'), 1 << 10);
      expect(spec(':is(#a, .b)'), 1 << 20);
      expect(spec(':where(#a)'), 0);
      expect(spec('a:has(.x)'), (1 << 10) | 1);
      expect(spec(':has(#a, .b)'), 1 << 20);
      expect(spec('*'), 0);
    });

    test('splits lists and drops unsupported selectors', () {
      expect(parser.parseList('a, b, .c').length, 3);
      expect(parser.parseList('a::before, b').length, 2);
      expect(parser.parseList('a::marker, b').length, 2);
      expect(parser.parseList('a:marker, b').length, 1);
      expect(parser.parseList('a::first-line, b').length, 2);
      expect(parser.parseList('a:first-letter, b').length, 2);
      expect(parser.parseList('a:has(b), c').length, 2);
      expect(parser.parseList('a:bogus(b), c').length, 1);
      expect(parser.parseList('a:has(), c').length, 1);
      expect(parser.parseList('a >').length, 0);
      expect(parser.parseList('').length, 0);
      expect(parser.parseList('a:hover:bogus').length, 0);
    });

    test('before and after are recorded on the selector', () {
      expect(
        parser.parseList('.a::before').single.pseudoElement,
        PseudoElement.before,
      );
      expect(
        parser.parseList('li:after').single.pseudoElement,
        PseudoElement.after,
      );
      expect(parser.parseList('.a').single.pseudoElement, PseudoElement.none);
    });

    test('handles combinators and escapes', () {
      final selector = parser.parseList('.a > .b + .c ~ .d .e').single;
      expect(selector.compounds.length, 5);
      expect(selector.combinators, [
        Combinator.child,
        Combinator.adjacent,
        Combinator.sibling,
        Combinator.descendant,
      ]);
      expect(selector.usesSiblingCombinator, isTrue);
      final escaped = parser.parseList(r'.md\:flex').single;
      expect(parser.atoms.resolve(escaped.subject.classes.single), 'md:flex');
    });

    test('reads hex escapes in names as the characters they stand for', () {
      String classOf(String text) => parser.atoms.resolve(
        parser.parseList(text).single.subject.classes.single,
      );
      expect(
        classOf(r'.grid-cols-\[repeat\(auto-fill\2c minmax\(8rem\2c 1fr\)\)\]'),
        'grid-cols-[repeat(auto-fill,minmax(8rem,1fr))]',
      );
      expect(classOf(r'.\31 0'), '10');
      expect(classOf(r'.a\3A b'), 'a:b');
      expect(classOf(r'.\000041x'), 'Ax');
      expect(classOf(r'.\0 a'), '\u{FFFD}a');
      expect(classOf(r'.\1F600'), '\u{1F600}');
      final listed = parser.parseList(r'.a\2c b, .c');
      expect(listed.length, 2);
      expect(parser.atoms.resolve(listed.first.subject.classes.single), 'a,b');
    });

    test('ancestor masks cover descendant and child links only', () {
      expect(parser.parseList('.a .b').single.needsAncestors, isTrue);
      expect(parser.parseList('.a > .b').single.needsAncestors, isTrue);
      expect(parser.parseList('.a + .b').single.needsAncestors, isFalse);
      expect(parser.parseList('.b').single.needsAncestors, isFalse);
    });

    test('ancestor masks reach past sibling links and into :is()', () {
      int slot(String name) => AncestorBloom.slot(parser.atoms.intern(name));
      final spaced = parser
          .parseList('.space-y-4 > :not([hidden]) ~ :not([hidden])')
          .single;
      expect(spaced.ancestorSlots, [slot('space-y-4')]);
      final nested = parser.parseList('.a .b + .c > .d ~ .e').single;
      expect(
        nested.ancestorSlots.toSet(),
        {slot('a'), slot('c')},
      );
      final inside = parser.parseList(':is(.wrap > :not(:last-child))').single;
      expect(inside.ancestorSlots, [slot('wrap')]);
      final shared = parser.parseList(':is(.p .x, .p > .y, .q .p *)').single;
      expect(shared.ancestorSlots, [slot('p')]);
      final none = parser.parseList(':is(.p .x, .y)').single;
      expect(none.needsAncestors, isFalse);
    });
  });

  group('matching', () {
    bool matches(String html, String id, String selector) {
      final doc = StyledDocument(html);
      final parsed = SelectorParser(doc.arena.atoms).parseList(selector);
      expect(parsed, isNotEmpty, reason: selector);
      return SelectorMatcher(doc.arena).matches(parsed.first, doc.byId(id));
    }

    const page =
        '<div class="card big" id="card"><ul id="list"><li id="a" class="x">A</li>'
        '<li id="b" data-k="v-1" title="Hello World">B</li><li id="c" class="x">C</li></ul>'
        '<p id="p"></p><input id="i" type="checkbox" checked><button id="btn" disabled>x</button></div>';

    test('type, class, id and attribute selectors', () {
      expect(matches(page, 'a', 'li'), isTrue);
      expect(matches(page, 'a', 'li.x'), isTrue);
      expect(matches(page, 'a', 'li.y'), isFalse);
      expect(matches(page, 'card', '.card.big'), isTrue);
      expect(matches(page, 'card', '#card'), isTrue);
      expect(matches(page, 'a', '#b'), isFalse);
      expect(matches(page, 'b', '[data-k]'), isTrue);
      expect(matches(page, 'b', '[data-k="v-1"]'), isTrue);
      expect(matches(page, 'b', '[data-k|="v"]'), isTrue);
      expect(matches(page, 'b', '[title^="Hello"]'), isTrue);
      expect(matches(page, 'b', '[title\$="World"]'), isTrue);
      expect(matches(page, 'b', '[title*="lo Wo"]'), isTrue);
      expect(matches(page, 'b', '[title~="World"]'), isTrue);
      expect(matches(page, 'b', '[title="hello world" i]'), isTrue);
      expect(matches(page, 'b', '[title="x"]'), isFalse);
      expect(matches(page, 'a', '[data-k]'), isFalse);
      expect(matches(page, 'p', '[id]'), isTrue);
      expect(matches(page, 'btn', '[disabled]'), isTrue);
    });

    test('combinators', () {
      expect(matches(page, 'a', '.card li'), isTrue);
      expect(matches(page, 'a', '.card > li'), isFalse);
      expect(matches(page, 'a', 'ul > li'), isTrue);
      expect(matches(page, 'b', 'li.x + li'), isTrue);
      expect(matches(page, 'c', 'li.x + li'), isFalse);
      expect(matches(page, 'c', 'li.x ~ li'), isTrue);
      expect(matches(page, 'p', 'ul + p'), isTrue);
    });

    test(':has() with child steps looks only that many levels down', () {
      const nested =
          '<ol id="o"><li><div><details></details></div></li></ol>'
          '<ol id="q"><li><details id="d"></details></li></ol>'
          '<ul id="u"><li></li><li class="n"><b id="bb"></b></li></ul>';
      expect(matches(nested, 'o', 'ol:has(> li > details)'), isFalse);
      expect(matches(nested, 'q', 'ol:has(> li > details)'), isTrue);
      expect(matches(nested, 'o', 'ol:has(> li details)'), isTrue);
      expect(matches(nested, 'o', 'ol:has(details)'), isTrue);
      expect(matches(nested, 'u', 'ul:has(> li + .n > b)'), isTrue);
      expect(matches(nested, 'u', 'ul:has(> li + .n b)'), isTrue);
      expect(matches(nested, 'u', 'ul:has(> .n + li)'), isFalse);
      expect(matches(nested, 'u', 'ul:has(> b)'), isFalse);
    });

    test('a compound named only through :is() carries that name', () {
      final parser = SelectorParser(AtomTable());
      final compound = parser
          .parseList(':is(.side ol):not(:has(> li))')
          .single
          .subject;
      expect(parser.atoms.resolve(compound.carriedName), 'ol');
      final grouped = parser.parseList(':where(.group):has(.on)').single;
      expect(parser.atoms.resolve(grouped.subject.carriedName), 'group');
      expect(grouped.subject.namesOnly.pseudos, isEmpty);
      expect(grouped.subject.namesOnly.classes.length, 1);
      final either = parser.parseList(':is(.a, .b)').single;
      expect(either.subject.carriedName, -1);
    });

    test('structural pseudo-classes', () {
      expect(matches(page, 'a', 'li:first-child'), isTrue);
      expect(matches(page, 'b', 'li:first-child'), isFalse);
      expect(matches(page, 'c', 'li:last-child'), isTrue);
      expect(matches(page, 'b', 'li:nth-child(2)'), isTrue);
      expect(matches(page, 'b', 'li:nth-child(even)'), isTrue);
      expect(matches(page, 'c', 'li:nth-child(odd)'), isTrue);
      expect(matches(page, 'c', 'li:nth-child(n+3)'), isTrue);
      expect(matches(page, 'a', 'li:nth-child(-n+2)'), isTrue);
      expect(matches(page, 'c', 'li:nth-child(-n+2)'), isFalse);
      expect(matches(page, 'c', 'li:nth-last-child(1)'), isTrue);
      expect(matches(page, 'b', 'li:nth-of-type(2)'), isTrue);
      expect(matches(page, 'p', 'p:only-of-type'), isTrue);
      expect(matches(page, 'p', ':empty'), isTrue);
      expect(matches(page, 'list', ':empty'), isFalse);
      expect(matches(page, 'a', 'li:first-of-type'), isTrue);
    });

    test('logical and form pseudo-classes', () {
      expect(matches(page, 'b', 'li:not(.x)'), isTrue);
      expect(matches(page, 'a', 'li:not(.x)'), isFalse);
      expect(matches(page, 'a', ':is(.x, .y)'), isTrue);
      expect(matches(page, 'a', ':where(.y)'), isFalse);
      expect(matches(page, 'i', 'input:checked'), isTrue);
      expect(matches(page, 'btn', 'button:disabled'), isTrue);
      expect(matches(page, 'btn', 'button:enabled'), isFalse);
      expect(matches(page, 'i', 'input:enabled'), isTrue);
    });

    test('root and hover state', () {
      final doc = StyledDocument('<p id="p">x</p>');
      final matcher = SelectorMatcher(doc.arena);
      final parser = SelectorParser(doc.arena.atoms);
      expect(
        matcher.matches(parser.parseList(':root').single, doc.byTag('html')),
        isTrue,
      );
      expect(
        matcher.matches(parser.parseList(':root').single, doc.byId('p')),
        isFalse,
      );
      final hover = parser.parseList('p:hover').single;
      expect(matcher.matches(hover, doc.byId('p')), isFalse);
      doc.arena.stateFlags[doc.byId('p')] |= StateFlags.hover;
      expect(matcher.matches(hover, doc.byId('p')), isTrue);
    });
  });

  group('Bloom filter', () {
    test('has no false negatives', () {
      var low = 0;
      var high = 0;
      for (final atom in [70, 211, 5000, 99999]) {
        low |= Bloom.low(atom);
        high |= Bloom.high(atom);
      }
      for (final atom in [70, 211, 5000, 99999]) {
        expect(low & Bloom.low(atom), Bloom.low(atom));
        expect(high & Bloom.high(atom), Bloom.high(atom));
      }
    });
  });
}
