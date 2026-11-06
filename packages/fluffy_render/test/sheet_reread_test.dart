import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A page reads all its sheets again whenever one may have changed: a file
/// that arrives, a `<link>` or `<style>` a script adds, a rule it inserts.
/// While a page loads that happens again and again, so reading sheets that
/// did not change must cost neither a restyle nor a new copy of the text.
void main() {
  _keptOnce();
  const linked =
      '.card { padding: 4px; background: url(img/a.png) } '
      'p { margin: 0 }';
  final cards = [
    for (var index = 0; index < 300; index++)
      '<div class="card"><p id="p$index">card $index</p></div>',
  ].join();

  FluffyDocument load(Map<String, String> files, {String head = ''}) {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..resolveStyleSheet = (href) => files[href];
    document.loadString(
      '<html><head><link rel="stylesheet" href="css/site.css">$head'
      '<style>.card { border: 1px solid }</style></head>'
      '<body>$cards</body></html>',
    );
    document.pump(400, 600);
    return document;
  }

  test('sheets read again unchanged restyle nothing and keep layout', () {
    final document = load({'css/site.css': linked});
    final styled = document.styles.stats.nodesStyled;
    final blocks = document.layout.blocksLaidOut;
    final top = document.rect('p120');
    document.reloadStyles();
    document.pump(400, 600);
    expect(document.styles.stats.nodesStyled, styled);
    expect(document.layout.blocksLaidOut, blocks);
    expect(document.rect('p120'), top);
  });

  test('a link whose file has not arrived changes nothing until it does', () {
    final files = {'css/site.css': linked};
    final document = load(files, head: '<link rel="stylesheet" href="b.css">');
    final styled = document.styles.stats.nodesStyled;
    document.reloadStyles();
    expect(document.styles.stats.nodesStyled, styled);
    files['b.css'] = '#p7 { padding-top: 30px }';
    document.reloadStyles();
    document.pump(400, 600);
    expect(document.styles.stats.nodesStyled, greaterThan(styled));
    final fresh = load({
      ...files,
    }, head: '<link rel="stylesheet" href="b.css">');
    for (final id in ['p6', 'p7', 'p8', 'p299']) {
      expect(document.rect(id), fresh.rect(id), reason: id);
    }
  });

  test('a sheet read again is not scanned or rewritten again', () {
    final cache = SheetCache.shared;
    final document = load({'css/site.css': linked});
    final hits = document.sheetTextHits;
    final misses = cache.misses;
    document.reloadStyles();
    document.reloadStyles();
    expect(document.sheetTextHits - hits, greaterThanOrEqualTo(4));
    expect(cache.misses, misses);
  });

  test('a changed style element restyles as a fresh load does', () {
    final document = load({'css/site.css': linked});
    document.extraSheets.add('.card { padding: 9px }');
    document.reloadStyles();
    document.pump(400, 600);
    final fresh = load({'css/site.css': linked})
      ..extraSheets.add('.card { padding: 9px }')
      ..reloadStyles()
      ..pump(400, 600);
    for (final id in ['p0', 'p150', 'p299']) {
      expect(document.rect(id), fresh.rect(id), reason: id);
    }
  });
  group('a style a component puts in its shadow tree', () {
    const shadowCss = '.label { padding-left: 6px } :host { margin-top: 2px }';
    String hosts(Set<int> styled) => [
      for (var index = 0; index < 8; index++)
        '<x-card id="h$index"><template shadowrootmode="open">'
            '<span class="label">in $index</span><slot></slot>'
            '${switch (styled.contains(index)) {
              true => '<style>$shadowCss</style>',
              false => '',
            }}</template><p id="s$index">slotted</p></x-card>',
    ].join();

    FluffyDocument shadowPage({Set<int> styled = const {}}) {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      )..resolveStyleSheet = (href) => {'css/site.css': linked}[href];
      document.loadString(
        '<html><head><link rel="stylesheet" href="css/site.css"></head>'
        '<body>$cards${hosts(styled)}</body></html>',
      );
      document.pump(400, 600);
      return document;
    }

    /// Puts [css] in a `<style>` at the end of the shadow tree of `h[index]`.
    void addStyle(FluffyDocument document, int index, String css) {
      final arena = document.arena;
      final host = arena.elementById(arena.atoms.intern('h$index'));
      final root = arena.shadow.rootOf(host);
      final style = arena.createElement(Atoms.style);
      arena
        ..appendChild(style, arena.createTextNode(css))
        ..appendChild(root, style);
    }

    test('restyles only that tree, as styling the page afresh does', () {
      final document = shadowPage();
      final styled = document.styles.stats.nodesStyled;
      for (final index in [2, 5]) {
        addStyle(document, index, shadowCss);
      }
      document.reloadStyles();
      document.pump(400, 600);
      expect(document.sheetRestyles, 1);
      expect(document.styles.stats.nodesStyled - styled, lessThan(40));
      final fresh = shadowPage(styled: {2, 5});
      for (final id in ['h1', 'h2', 'h5', 's2', 's5', 'h7', 'p299']) {
        expect(document.rect(id), fresh.rect(id), reason: id);
      }
      final arena = document.arena;
      final label =
          arena.firstChildIdx[arena.shadow.rootOf(
            arena.elementById(arena.atoms.intern('h2')),
          )];
      expect(document.styles.styleOf(label).pxOf(Prop.paddingLeft), 6);
      final other =
          arena.firstChildIdx[arena.shadow.rootOf(
            arena.elementById(arena.atoms.intern('h3')),
          )];
      expect(document.styles.styleOf(other).pxOf(Prop.paddingLeft), 0);
    });

    test('one that looks across trees restyles the page', () {
      final document = shadowPage();
      addStyle(document, 1, '.label + slot { color: red }');
      document.reloadStyles();
      expect(document.sheetRestyles, 1);
      final styled = document.styles.stats.nodesStyled;
      addStyle(document, 2, ':host(:has(p)) { color: blue }');
      document.reloadStyles();
      expect(document.styles.stats.nodesStyled - styled, greaterThan(300));
    });
  });
  group('a sheet put among the others', () {
    // Two linked sheets; a script then adds a <style> between them, as a
    // page that styles its components from script does.
    const late = '.card { padding: 2px } #p3 { margin-left: 7px }';
    final files = {
      'a.css': '.card { padding: 4px; border: 1px solid }',
      'b.css': '.card { padding: 5px } p { margin: 0 }',
    };

    FluffyDocument page({String middle = ''}) {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      )..resolveStyleSheet = (href) => files[href];
      document.loadString(
        '<html><head><link rel="stylesheet" href="a.css">'
        '${switch (middle.isEmpty) {
          true => '',
          false => '<style>$middle</style>',
        }}'
        '<link rel="stylesheet" href="b.css"></head>'
        '<body>$cards</body></html>',
      );
      document.pump(400, 600);
      return document;
    }

    void insert(FluffyDocument document, String css) {
      final arena = document.arena;
      final links = [
        for (var node = 0; node < arena.length; node++)
          if (arena.tagAtom[node] == Atoms.link) node,
      ];
      final style = arena.createElement(Atoms.style);
      arena
        ..appendChild(style, arena.createTextNode(css))
        ..insertBefore(arena.parentIdx[links[1]], style, links[1]);
    }

    void same(FluffyDocument document, FluffyDocument fresh) {
      for (final id in ['p0', 'p3', 'p150', 'p299']) {
        expect(document.rect(id), fresh.rect(id), reason: id);
      }
    }

    test('restyles the elements its rules name, keeping the order of the '
        'sheets around it', () {
      final document = page();
      final styled = document.styles.stats.nodesStyled;
      insert(document, late);
      document.reloadStyles();
      document.pump(400, 600);
      // The cards and #p3, not the whole page; b.css still wins.
      expect(document.styles.stats.nodesStyled - styled, lessThan(700));
      same(document, page(middle: late));
    });

    test('with a rule for every element restyles every element', () {
      const every = '* { margin-top: 1px }';
      final document = page();
      insert(document, every);
      document.reloadStyles();
      document.pump(400, 600);
      same(document, page(middle: every));
    });

    test('of hundreds of rules is filed where it goes and restyles only '
        'what it names', () {
      final many = [
        for (var index = 0; index < 500; index++) '.x$index { color: red }',
        '#p3 { margin-left: 7px }',
      ].join(' ');
      final document = page();
      final styled = document.styles.stats.nodesStyled;
      insert(document, many);
      document.reloadStyles();
      document.pump(400, 600);
      expect(document.styles.stats.nodesStyled - styled, lessThan(50));
      same(document, page(middle: many));
    });

    test('with a rule for another medium keeps what the chains of '
        'ancestors matched, and leaves that rule out', () {
      const media =
          '@media (max-width: 100px) { .card { padding: 9px } } '
          '.card { padding: 2px }';
      final document = page();
      final scans = document.styles.stats.chainScans;
      insert(document, media);
      document.reloadStyles();
      document.pump(400, 600);
      // The style element put in is the one new chain.
      expect(document.styles.stats.chainScans - scans, lessThan(2));
      same(document, page(middle: media));
    });

    test('with many rules, one of them for the cards, gives what a fresh '
        'load gives', () {
      final many = [
        for (var index = 0; index < 200; index++) '.x$index { color: red }',
        '.card { padding: 3px }',
      ].join(' ');
      final document = page();
      insert(document, many);
      document.reloadStyles();
      document.pump(400, 600);
      same(document, page(middle: many));
    });
  });
}

void _keptOnce() {
  test('a page loaded again holds its sheets as the parsed sheets keep '
      'them, not each read anew', () {
    // Text no other test reads, so the process's parsed sheets start
    // without it.
    final linked = [
      for (var rule = 0; rule < 200; rule++)
        '.kept-once-$rule { margin-left: ${rule % 7}px }',
    ].join('\n');
    FluffyDocument load() {
      final document =
          FluffyDocument(
              fonts: FontResolver(
                sansSerif: 'Ahem',
                monospace: 'Ahem',
                serif: 'Ahem',
              ),
            )
            ..resolveStyleSheet = (href) => switch (href) {
              // A file read from disk is a new string each time.
              'site.css' => String.fromCharCodes(linked.codeUnits),
              _ => null,
            };
      document
        ..loadString(
          '<html><head><link rel="stylesheet" href="site.css"></head>'
          '<body><p class="kept-once-3">a</p></body></html>',
        )
        ..pump(400, 600);
      return document;
    }

    final first = load();
    final second = load();
    final held = second.heldSheetTexts.toList();
    expect(held, isNotEmpty);
    for (final text in held) {
      expect(text, linked);
      expect(identical(text, first.heldSheetTexts.first), isTrue);
    }
    first.dispose();
    second.dispose();
  });
}
