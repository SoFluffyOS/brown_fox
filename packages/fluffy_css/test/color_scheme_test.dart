import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

const _black = 0xFF000000;
const _white = 0xFFFFFFFF;
const _darkCanvas = 0xFF121212;
const _darkField = 0xFF3B3B3B;
const _lightField = 0xFFFFFFFF;

const _dark = MediaEnvironment(darkDefaults: true, prefersDark: true);

const _page =
    '<p id="p">x <a id="a" href="#">y</a></p><input id="i">'
    '<button id="b">z</button>';

StyledDocument _doc(
  String body, {
  String css = '',
  String head = '',
  MediaEnvironment environment = const MediaEnvironment(),
}) => StyledDocument(
  '<html><head>$head</head><body>$body</body></html>',
  extraCss: css,
  environment: environment,
);

void main() {
  group('dark defaults only help a page that chose no colours', () {
    test('a plain page gets light text, links and controls', () {
      final doc = _doc(_page, environment: _dark);
      expect(doc.styleOfId('p').color, _white);
      expect(doc.styleOfId('a').color, 0xFF9E9EFF);
      expect(doc.styleOfId('i').color, _white);
      expect(doc.styleOfId('i').backgroundColor, _darkField);
      expect(doc.styleOfId('b').backgroundColor, 0xFF6B6B6B);
      expect(doc.engine.canvasColor, _darkCanvas);
    });

    test('the host can pick the canvas a dark page is painted on', () {
      const hostCanvas = 0xFF1E2024;
      final doc = _doc(
        _page,
        environment: const MediaEnvironment(
          darkDefaults: true,
          prefersDark: true,
          darkCanvas: hostCanvas,
        ),
      );
      expect(doc.engine.canvasColor, hostCanvas);
      final light = _doc(
        _page,
        css: 'body { background: #fff }',
        environment: const MediaEnvironment(
          darkDefaults: true,
          prefersDark: true,
          darkCanvas: hostCanvas,
        ),
      );
      expect(light.engine.canvasColor, 0);
    });

    test('the same page in light keeps the light defaults', () {
      final doc = _doc(_page);
      expect(doc.styleOfId('p').color, _black);
      expect(doc.styleOfId('a').color, 0xFF0000EE);
      expect(doc.styleOfId('i').backgroundColor, _lightField);
      expect(doc.engine.canvasColor, 0);
    });

    test('a light body background keeps dark text and light controls', () {
      final doc = _doc(
        _page,
        css: 'body { background: #fff }',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, _black);
      expect(doc.styleOfId('a').color, 0xFF0000EE);
      expect(doc.styleOfId('i').backgroundColor, _lightField);
      expect(doc.engine.canvasColor, 0);
    });

    test('a light root background does the same', () {
      final doc = _doc(
        _page,
        css: 'html { background: white }',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, _black);
    });

    test('a dark background of the page itself gets light text', () {
      final doc = _doc(
        _page,
        css: 'body { background: #111 }',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, _white);
    });

    test('a light wrapper around the page makes it light', () {
      final doc = _doc(
        '<div id="app" style="background: #fafafa">$_page</div>',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, _black);
    });

    test('a light block among the first two of the body counts', () {
      final doc = _doc(
        '<header>h</header><main style="background: #fff">$_page</main>',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, _black);
    });

    test('a narrow light card or a later block does not', () {
      final card = _doc(
        '<div style="background: #fff; width: 300px">x</div>$_page',
        environment: _dark,
      );
      expect(card.styleOfId('p').color, _white);
      final later = _doc(
        '<div>a</div><div>b</div><div style="background: #fff">c</div>$_page',
        environment: _dark,
      );
      expect(later.styleOfId('p').color, _white);
    });

    test('color-scheme: light keeps dark text with no background', () {
      for (final scheme in ['light', 'only light']) {
        final doc = _doc(
          _page,
          css: ':root { color-scheme: $scheme }',
          environment: _dark,
        );
        expect(doc.styleOfId('p').color, _black, reason: scheme);
        expect(doc.styleOfId('i').backgroundColor, _lightField, reason: scheme);
        expect(doc.engine.canvasColor, 0, reason: scheme);
      }
    });

    test('a page that lists light and dark follows the preference', () {
      final dark = _doc(
        _page,
        css: ':root { color-scheme: light dark }',
        environment: _dark,
      );
      expect(dark.styleOfId('p').color, _white);
      final light = _doc(
        _page,
        css: ':root { color-scheme: light dark }',
        environment: const MediaEnvironment(darkDefaults: true),
      );
      expect(light.styleOfId('p').color, _black);
    });

    test('an element that asks for light inside a dark page gets it', () {
      final doc = _doc(
        '<div style="color-scheme: light"><input id="inner"></div>$_page',
        environment: _dark,
      );
      expect(doc.styleOfId('inner').backgroundColor, _lightField);
      expect(doc.styleOfId('i').backgroundColor, _darkField);
      expect(doc.styleOfId('p').color, _white);
    });

    test('a script that gives the body a background flips the page', () {
      final doc = _doc(_page, environment: _dark);
      expect(doc.styleOfId('p').color, _white);
      final body = doc.byTag('body');
      final style = doc.arena.atoms.intern('style');
      doc.arena.setAttribute(body, style, 'background: #fff');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('p').color, _black);
      doc.arena.setAttribute(body, style, '');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('p').color, _white);
    });

    test('a page already shown does not turn dark and back on a switch', () {
      final doc = _doc(_page, css: 'body { background: #fff }');
      expect(doc.styleOfId('p').color, _black);
      doc.engine.stats.reset();
      expect(doc.engine.setEnvironment(_dark), isTrue);
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, _black);
      expect(doc.engine.stats.nodesStyled, lessThan(20));
      expect(doc.engine.setEnvironment(const MediaEnvironment()), isTrue);
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, _black);
    });

    test('a plain page follows the switch to dark and back', () {
      final doc = _doc(_page);
      expect(doc.styleOfId('p').color, _black);
      expect(doc.engine.setEnvironment(_dark), isTrue);
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, _white);
      expect(doc.engine.setEnvironment(const MediaEnvironment()), isTrue);
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, _black);
    });

    test('a sliced first pass settles the page too', () {
      final arena = DocumentArena(AtomTable());
      final html = StringBuffer('<html><body style="background: #fff">');
      for (var index = 0; index < 300; index++) {
        html.write('<p>$index</p>');
      }
      html.write('<p id="last">end</p></body></html>');
      HtmlParser(arena).parse(StringSourceText(html.toString()));
      final engine = StyleEngine(arena, environment: _dark);
      var done = false;
      for (var turn = 0; turn < 1000 && !done; turn++) {
        done = engine.resolveSlice(const Duration(microseconds: 200));
      }
      expect(done, isTrue);
      final last = arena.elementById(arena.atoms.intern('last'));
      expect(engine.styleOf(last).color, _black);
    });
  });

  group('color-scheme', () {
    test('dark in a regular browser gives the dark defaults', () {
      final doc = _doc(_page, css: ':root { color-scheme: dark }');
      expect(doc.styleOfId('p').color, _white);
      expect(doc.styleOfId('a').color, 0xFF9E9EFF);
      expect(doc.styleOfId('i').color, _white);
      expect(doc.styleOfId('i').backgroundColor, _darkField);
      expect(doc.engine.canvasColor, _darkCanvas);
    });

    test('a background of the page does not undo an explicit dark', () {
      final doc = _doc(
        _page,
        css: ':root { color-scheme: dark } body { background: #fff }',
      );
      expect(doc.styleOfId('p').color, _white);
    });

    test('it inherits, and an element can choose its own', () {
      final doc = _doc(
        '<div id="d" style="color-scheme: dark"><input id="in">'
        '<span id="s">x</span></div><input id="out">',
      );
      expect(doc.styleOfId('in').backgroundColor, _darkField);
      expect(doc.styleOfId('out').backgroundColor, _lightField);
      // Text colour is inherited from the root, not set by the element.
      expect(doc.styleOfId('s').color, _black);
      expect(doc.engine.canvasColor, 0);
    });

    test('light dark follows the preference, as does dark light', () {
      for (final scheme in ['light dark', 'dark light']) {
        final light = _doc(_page, css: ':root { color-scheme: $scheme }');
        expect(light.styleOfId('p').color, _black, reason: scheme);
        final dark = _doc(
          _page,
          css: ':root { color-scheme: $scheme }',
          environment: const MediaEnvironment(prefersDark: true),
        );
        expect(dark.styleOfId('p').color, _white, reason: scheme);
        expect(dark.engine.canvasColor, _darkCanvas, reason: scheme);
      }
    });

    test('a switch of the preference restyles a page that lists both', () {
      final doc = _doc(_page, css: ':root { color-scheme: light dark }');
      expect(doc.styleOfId('p').color, _black);
      expect(
        doc.engine.setEnvironment(const MediaEnvironment(prefersDark: true)),
        isTrue,
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, _white);
    });

    test('light, only light and normal are light', () {
      for (final scheme in ['light', 'only light', 'light only', 'normal']) {
        final doc = _doc(
          _page,
          css: ':root { color-scheme: $scheme }',
          environment: const MediaEnvironment(prefersDark: true),
        );
        expect(doc.styleOfId('p').color, _black, reason: scheme);
      }
    });

    test('only dark and a custom name beside dark are dark', () {
      for (final scheme in ['only dark', 'dark only', 'dark foo']) {
        final doc = _doc(_page, css: ':root { color-scheme: $scheme }');
        expect(doc.styleOfId('p').color, _white, reason: scheme);
      }
    });

    test('a value that is not one is ignored', () {
      final doc = _doc(
        _page,
        css:
            ':root { color-scheme: normal dark } p { color-scheme: dark dark }',
      );
      expect(doc.styleOfId('p').color, _black);
      expect(doc.styleOfId('i').backgroundColor, _lightField);
    });

    test('it serializes as written, with only last', () {
      final doc = _doc(_page, css: ':root { color-scheme: only Light  DARK }');
      final style = doc.styleOf(doc.byTag('html'));
      expect(style.kindOf(Prop.colorScheme), ValueKind.atom);
      expect(
        doc.arena.atoms.resolve(style.numberOf(Prop.colorScheme).toInt()),
        'light dark only',
      );
    });

    test('system colors and light-dark() follow the scheme', () {
      const css =
          '#a { color: canvastext; background-color: canvas } '
          '#b { color: light-dark(#111111, #eeeeee) } '
          '#c { border: 2px solid light-dark(red, blue) }';
      const body = '<i id="a">a</i><i id="b">b</i><i id="c">c</i>';
      final light = _doc(body, css: css);
      expect(light.styleOfId('a').color, _black);
      expect(light.styleOfId('a').backgroundColor, _white);
      expect(light.styleOfId('b').color, 0xFF111111);
      expect(light.styleOfId('c').numberOf(Prop.borderTopColor), 0xFFFF0000);
      final dark = _doc(body, css: ':root { color-scheme: dark }$css');
      expect(dark.styleOfId('a').color, _white);
      expect(dark.styleOfId('a').backgroundColor, _darkCanvas);
      expect(dark.styleOfId('b').color, 0xFFEEEEEE);
      expect(dark.styleOfId('c').numberOf(Prop.borderTopColor), 0xFF0000FF);
    });

    test('an author color wins over the defaults in every scheme', () {
      final doc = _doc(
        _page,
        css: 'body { color: #333 } a { color: green }',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, 0xFF333333);
      expect(doc.styleOfId('a').color, 0xFF008000);
    });
  });

  group('meta color-scheme', () {
    const dark = '<meta name="color-scheme" content="dark">';

    test('dark makes the page dark', () {
      final doc = _doc(_page, head: dark);
      expect(doc.styleOfId('p').color, _white);
      expect(doc.styleOfId('i').backgroundColor, _darkField);
      expect(doc.engine.canvasColor, _darkCanvas);
    });

    test('light dark follows the preference', () {
      const both = '<meta name="color-scheme" content="light dark">';
      expect(_doc(_page, head: both).styleOfId('p').color, _black);
      final preferred = _doc(
        _page,
        head: both,
        environment: const MediaEnvironment(prefersDark: true),
      );
      expect(preferred.styleOfId('p').color, _white);
    });

    test('the first one counts, and the root can still choose', () {
      const two =
          '<meta name="color-scheme" content="dark">'
          '<meta name="color-scheme" content="light">';
      expect(_doc(_page, head: two).styleOfId('p').color, _white);
      final light = _doc(
        _page,
        head: dark,
        css: ':root { color-scheme: light }',
      );
      expect(light.styleOfId('p').color, _black);
      final normal = _doc(
        _page,
        head: dark,
        css: ':root { color-scheme: normal }',
      );
      expect(normal.styleOfId('p').color, _white);
    });

    test('a meta that says light keeps a page light in dark defaults', () {
      final doc = _doc(
        _page,
        head: '<meta name="color-scheme" content="light">',
        environment: _dark,
      );
      expect(doc.styleOfId('p').color, _black);
    });

    test('a meta added or changed later restyles the page', () {
      final doc = _doc(_page);
      expect(doc.styleOfId('p').color, _black);
      final meta = doc.arena.createElement(doc.arena.atoms.intern('meta'));
      doc.arena
        ..setAttribute(meta, doc.arena.atoms.intern('name'), 'color-scheme')
        ..setAttribute(meta, doc.arena.atoms.intern('content'), 'dark')
        ..appendChild(doc.byTag('head'), meta);
      doc.engine.resolveDirty();
      expect(doc.styleOfId('p').color, _white);
      doc.arena.setAttribute(meta, doc.arena.atoms.intern('content'), 'light');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('p').color, _black);
    });
  });

  group('prefers-color-scheme', () {
    const css = '@media (prefers-color-scheme: dark) { p { color: red } }';

    test('is driven by prefersDark alone', () {
      final defaults = _doc(
        '<p id="p">x</p>',
        css: css,
        environment: const MediaEnvironment(darkDefaults: true),
      );
      expect(defaults.styleOfId('p').color, _white);
      final scheme = _doc(
        '<p id="p">x</p>',
        css: ':root { color-scheme: dark }$css',
      );
      expect(scheme.styleOfId('p').color, _white);
      final preferred = _doc(
        '<p id="p">x</p>',
        css: css,
        environment: const MediaEnvironment(prefersDark: true),
      );
      expect(preferred.styleOfId('p').color, 0xFFFF0000);
      expect(preferred.engine.canvasColor, 0);
    });
  });
}
