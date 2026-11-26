import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

const _html = '<div id="c" class="c"><p id="t">x</p></div>';

void main() {
  group('container properties', () {
    test('container-type and container-name parse', () {
      final doc = StyledDocument(
        _html,
        extraCss: '.c { container-type: inline-size; container-name: card }',
      );
      final style = doc.styleOfId('c');
      expect(style.keywordOf(Prop.containerType), Kw.inlineSize);
      expect(
        doc.arena.atoms.resolve(style.rawAtom(Prop.containerName)),
        'card',
      );
      expect(doc.styleOfId('t').keywordOf(Prop.containerType), Kw.normal);
    });

    test('the container shorthand sets name and type', () {
      final doc = StyledDocument(
        _html,
        extraCss: '.c { container: side / size }',
      );
      final style = doc.styleOfId('c');
      expect(style.keywordOf(Prop.containerType), Kw.size);
      expect(
        doc.arena.atoms.resolve(style.rawAtom(Prop.containerName)),
        'side',
      );
    });

    test('the shorthand without a type leaves it normal', () {
      final doc = StyledDocument(_html, extraCss: '.c { container: side }');
      expect(doc.styleOfId('c').keywordOf(Prop.containerType), Kw.normal);
    });
  });

  group('@container parsing', () {
    ContainerQuery only(String css) {
      final sheet = StyleSheetParser(
        StyledDocument(_html).arena.atoms,
      ).parse(css);
      return sheet.rules.single.container.single;
    }

    test('an optional name comes before the condition', () {
      final named = only(
        '@container card (min-width: 300px) { p { color: red } }',
      );
      expect(named.name, 'card');
      expect(named.holds(300, 0, prefersDark: false), isTrue);
      expect(named.holds(299, 0, prefersDark: false), isFalse);
      expect(
        only('@container (min-width: 300px) { p { color: red } }').name,
        '',
      );
    });

    test('range syntax, both bounds and a flipped operand', () {
      final both = only(
        '@container (200px <= width < 400px) { p { color: red } }',
      );
      expect(both.holds(200, 0, prefersDark: false), isTrue);
      expect(both.holds(399, 0, prefersDark: false), isTrue);
      expect(both.holds(400, 0, prefersDark: false), isFalse);
      expect(both.holds(199, 0, prefersDark: false), isFalse);
      final flipped = only(
        '@container (300px < inline-size) { p { color: red } }',
      );
      expect(flipped.holds(301, 0, prefersDark: false), isTrue);
      expect(flipped.holds(300, 0, prefersDark: false), isFalse);
    });

    test('and, or and not combine conditions', () {
      final query = only(
        '@container (min-width: 100px) and (max-width: 200px) { p { color: red } }',
      );
      expect(query.holds(150, 0, prefersDark: false), isTrue);
      expect(query.holds(250, 0, prefersDark: false), isFalse);
      final negated = only(
        '@container not (width < 100px) { p { color: red } }',
      );
      expect(negated.holds(150, 0, prefersDark: false), isTrue);
      expect(negated.holds(50, 0, prefersDark: false), isFalse);
      final either = only(
        '@container (width < 100px) or (width > 500px) { p { color: red } }',
      );
      expect(either.holds(50, 0, prefersDark: false), isTrue);
      expect(either.holds(300, 0, prefersDark: false), isFalse);
    });

    test('block-size and aspect-ratio read the height', () {
      final tall = only(
        '@container (min-block-size: 100px) { p { color: red } }',
      );
      expect(tall.holds(10, 100, prefersDark: false), isTrue);
      expect(tall.holds(10, -1, prefersDark: false), isFalse);
      final ratio = only('@container (aspect-ratio > 1) { p { color: red } }');
      expect(ratio.holds(200, 100, prefersDark: false), isTrue);
      expect(ratio.holds(100, 200, prefersDark: false), isFalse);
    });

    test('style() queries never hold', () {
      final style = only('@container style(--x: 1) { p { color: red } }');
      expect(style.holds(500, 500, prefersDark: false), isFalse);
    });

    test('nested containers keep every query, outermost first', () {
      final sheet = StyleSheetParser(StyledDocument(_html).arena.atoms).parse(
        '@container a (min-width: 1px) { @container (min-width: 2px) '
        '{ p { color: red } } }',
      );
      final queries = sheet.rules.single.container;
      expect(queries.map((query) => query.name), ['a', '']);
    });

    test('rules after the block carry no query', () {
      final sheet = StyleSheetParser(StyledDocument(_html).arena.atoms).parse(
        '@container (min-width: 1px) { p { color: red } } p { color: blue }',
      );
      expect(sheet.rules.map((rule) => rule.container.length), [1, 0]);
    });
  });

  group('@container in the cascade', () {
    const css =
        '.c { container-type: inline-size } '
        '@container (min-width: 400px) { p { color: #00ff00 } }';

    void layoutAs(StyledDocument doc, double width) {
      doc.arena.layoutBoxes[doc.byId('c') * 4 + 2] = width;
    }

    test('before layout the viewport stands in for the container', () {
      final wide = StyledDocument(
        _html,
        extraCss: css,
        environment: const MediaEnvironment(width: 900),
      );
      expect(wide.styleOfId('t').color, 0xFF00FF00);
      final narrow = StyledDocument(
        _html,
        extraCss: css,
        environment: const MediaEnvironment(width: 300),
      );
      expect(narrow.styleOfId('t').color, isNot(0xFF00FF00));
    });

    test('a container size that flips an answer queues a restyle', () {
      final doc = StyledDocument(
        _html,
        extraCss: css,
        environment: const MediaEnvironment(width: 900),
      );
      layoutAs(doc, 300);
      expect(doc.engine.updateContainerQueries(), isTrue);
      doc.engine.resolveDirty();
      expect(doc.styleOfId('t').color, isNot(0xFF00FF00));
      layoutAs(doc, 500);
      expect(doc.engine.updateContainerQueries(), isTrue);
      doc.engine.resolveDirty();
      expect(doc.styleOfId('t').color, 0xFF00FF00);
    });

    test('a size change that flips nothing restyles nothing', () {
      final doc = StyledDocument(
        _html,
        extraCss: css,
        environment: const MediaEnvironment(width: 900),
      );
      layoutAs(doc, 450);
      expect(doc.engine.updateContainerQueries(), isFalse);
      layoutAs(doc, 800);
      expect(doc.engine.updateContainerQueries(), isFalse);
    });

    test('a page without container queries pays nothing', () {
      final doc = StyledDocument(_html, extraCss: '.c { color: red }');
      expect(doc.engine.updateContainerQueries(), isFalse);
    });

    test('a rule only matches below a container of the right type', () {
      final doc = StyledDocument(
        _html,
        extraCss:
            '.c { container-type: size } '
            '@container (min-height: 100px) { p { color: #00ff00 } }',
      );
      doc.arena.layoutBoxes[doc.byId('c') * 4 + 2] = 200;
      doc.arena.layoutBoxes[doc.byId('c') * 4 + 3] = 150;
      doc.engine.updateContainerQueries();
      doc.engine.resolveDirty();
      expect(doc.styleOfId('t').color, 0xFF00FF00);
    });
  });
}
