import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/src/cascade/presentational_hints.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _html =
    '<!doctype html><html><body><h1 id="h">t</h1><ul><li id="li">x</li></ul>'
    '<a href="#" id="a">l</a><table><tr><td id="td">c</td></tr></table>'
    '<pre id="pre">p</pre></body></html>';

List<Object?> _styles(AtomTable atoms) {
  final arena = DocumentArena(atoms);
  HtmlParser(arena).parse(const StringSourceText(_html));
  final engine = StyleEngine(arena)..resolveAll();
  return [
    for (final id in ['h', 'li', 'a', 'td', 'pre'])
      () {
        final style = engine.styleOf(arena.elementById(arena.atoms.intern(id)));
        return (
          style.pxOf(Prop.fontSize),
          style.pxOf(Prop.marginTop),
          style.pxOf(Prop.paddingLeft),
          style.color,
        );
      }(),
  ];
}

void main() {
  test('documents on the shared user-agent sheet style like any other', () {
    final own = _styles(AtomTable());
    final shared = _styles(documentAtoms());
    expect(shared, own);
  });

  test('a table copied before the sheet was parsed still styles', () {
    final early = AtomTable.fromShared();
    documentAtoms();
    expect(_styles(early), _styles(AtomTable()));
  });

  test('author sheets add to the shared one without changing it', () {
    String color(String css) {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(
        arena,
      ).parse(const StringSourceText('<a id="a" href="#">x</a>'));
      final engine = StyleEngine(arena)..addAuthorSheet(css);
      engine.resolveAll();
      final style = engine.styleOf(arena.elementById(arena.atoms.intern('a')));
      return style.color.toRadixString(16);
    }

    expect(color('a { color: #ff0000 }'), 'ffff0000');
    expect(color(''), 'ff0000ee');
  });

  test('creating a document needs no parse of the sheet', () {
    documentAtoms();
    final watch = Stopwatch()..start();
    for (var run = 0; run < 200; run++) {
      StyleEngine(DocumentArena(documentAtoms()));
    }
    // Parsing it each time costs over a millisecond.
    expect(watch.elapsedMicroseconds / 200, lessThan(900));
  });

  test('a document files only its own rules: the user-agent ones come from '
      'an index built once for every document', () {
    StyleEngine document(String css) {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(arena).parse(
        const StringSourceText(
          '<p id="p">x</p><button id="b" disabled>b</button>',
        ),
      );
      return StyleEngine(arena)
        ..addAuthorSheet(css)
        ..resolveAll();
    }

    document('p { color: red }');
    final before = IndexedRule.made;
    final engine = document('p { color: blue } b { margin: 1px }');
    // Filing the user-agent sheet again made a few hundred.
    expect(IndexedRule.made - before, lessThan(10));
    final arena = engine.arena;
    final p = engine.styleOf(arena.elementById(arena.atoms.intern('p')));
    expect(p.color, 0xff0000ff);
    expect(p.pxOf(Prop.marginTop), 16);
  });

  test('a document with no sheet of its own copies no rule index: it reads '
      'the one built for every document', () {
    StyleEngine document() {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(arena).parse(
        const StringSourceText(
          '<p id="p">x</p><button id="b" disabled>b</button>',
        ),
      );
      return StyleEngine(arena, sharedAtoms: true)..resolveAll();
    }

    document();
    final before = RuleIndex.copies;
    final engine = document();
    // Each document copied the user-agent index's 27 halves.
    expect(RuleIndex.copies - before, 0);
    final arena = engine.arena;
    final p = engine.styleOf(arena.elementById(arena.atoms.intern('p')));
    expect(p.pxOf(Prop.marginTop), 16);
    final button = engine.styleOf(arena.elementById(arena.atoms.intern('b')));
    final ownArena = DocumentArena(AtomTable());
    HtmlParser(ownArena).parse(
      const StringSourceText('<button id="b" disabled>b</button>'),
    );
    final own = StyleEngine(ownArena)..resolveAll();
    final ownButton = own.styleOf(
      ownArena.elementById(ownArena.atoms.intern('b')),
    );
    expect(button.color, ownButton.color);
    // A sheet added later files its rules into a copy of its own.
    engine
      ..addAuthorSheet('p { margin-top: 3px }')
      ..resolveAll();
    expect(
      engine
          .styleOf(arena.elementById(arena.atoms.intern('p')))
          .pxOf(
            Prop.marginTop,
          ),
      3,
    );
    // The index every document reads is left as it was.
    final next = document();
    final nextArena = next.arena;
    expect(
      next
          .styleOf(nextArena.elementById(nextArena.atoms.intern('p')))
          .pxOf(Prop.marginTop),
      16,
    );
  });

  test('an engine over a document with no sheet of its own makes no rule '
      'index', () {
    StyleEngine document() {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(arena).parse(const StringSourceText('<p id="p">x</p>'));
      return StyleEngine(arena, sharedAtoms: true)..resolveAll();
    }

    document();
    final before = RuleIndex.made;
    final engine = document();
    // Its empty sets, replaced by the first build, made 27.
    expect(RuleIndex.made - before, 0);
    final arena = engine.arena;
    final p = engine.styleOf(arena.elementById(arena.atoms.intern('p')));
    expect(p.pxOf(Prop.marginTop), 16);
  });

  test('engines over a shared atom table share one table of presentational '
      'hints', () {
    final atoms = documentAtoms();
    String fill() {
      final arena = DocumentArena(atoms);
      HtmlParser(arena).parse(
        const StringSourceText('<svg><rect id="r" fill="red"/></svg>'),
      );
      final engine = StyleEngine(arena, sharedAtoms: true)..resolveAll();
      final rect = arena.elementById(arena.atoms.intern('r'));
      final style = engine.styleOf(rect);
      return '${style.kindOf(Prop.fill)} ${style.numberOf(Prop.fill)}';
    }

    final first = fill();
    final before = PresentationalHints.count;
    expect(fill(), first);
    // Each engine made its own, interning some 90 names.
    expect(PresentationalHints.count - before, 0);
  });

  test('a document styled whole looks over no rule to learn what may wait '
      'unstyled', () {
    final arena = DocumentArena(documentAtoms());
    HtmlParser(arena).parse(
      const StringSourceText('<p id="p">x</p><q id="q">y</q>'),
    );
    final engine = StyleEngine(arena, sharedAtoms: true)
      ..styleOnDemand = false
      ..resolveAll();
    // Every user-agent rule was looked over after each index build.
    expect(engine.stats.reachRules, 0);
    final p = engine.styleOf(arena.elementById(arena.atoms.intern('p')));
    expect(p.pxOf(Prop.marginTop), 16);
  });

  test('documents sharing the user-agent index match its rules filed under '
      'several tags each on their own', () {
    const html =
        '<button id="b" disabled>b</button><input id="i" disabled>'
        '<select id="s" disabled></select>';
    (StyleEngine, DocumentArena) open() {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(arena).parse(const StringSourceText(html));
      return (StyleEngine(arena), arena);
    }

    List<int> colors(StyleEngine engine, DocumentArena arena) => [
      for (final id in ['b', 'i', 's'])
        engine.styleOf(arena.elementById(arena.atoms.intern(id))).color,
    ];

    final (first, firstArena) = open();
    final (second, secondArena) = open();
    // Turn about, so each match of one runs between the other's.
    first.resolveAll();
    second.resolveAll();
    first
      ..addAuthorSheet('p { color: red }')
      ..resolveAll();
    second.resolveAll();
    final ownArena = DocumentArena(AtomTable());
    HtmlParser(ownArena).parse(const StringSourceText(html));
    final own = StyleEngine(ownArena)..resolveAll();
    expect(colors(first, firstArena), colors(own, ownArena));
    expect(colors(second, secondArena), colors(own, ownArena));
  });
}
