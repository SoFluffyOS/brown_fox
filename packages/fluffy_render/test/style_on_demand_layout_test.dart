import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

const _css =
    'body { margin: 0; font-size: 10px } section { padding: 4px } '
    '.card { margin-bottom: 6px } .card h2 { font-size: 16px } '
    '.badge::before { content: "* " } .fixed { position: fixed; top: 0 } '
    '.hidden { display: none } .lift { margin-top: -8px }';

String _page(int sections) {
  final out = StringBuffer('<html><body>');
  for (var index = 0; index < sections; index++) {
    final extra = switch (index % 9) {
      0 => '<p class="hidden">gone</p>',
      4 => '<p class="lift">up</p>',
      _ => '',
    };
    out.write(
      '<section class="card" id="s$index"><h2>Title $index</h2>'
      '<p>Some words in a paragraph <span class="badge">$index</span></p>'
      '$extra</section>',
    );
  }
  out.write('<div class="fixed" id="bar">bar</div></body></html>');
  return out.toString();
}

FluffyDocument _open({required bool onDemand}) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    styleOnDemand: onDemand,
  )..extraSheets.add(_css);
  document.loadString(_page(2000));
  return document;
}

List<String> _boxes(FluffyDocument document) {
  final arena = document.arena;
  final layout = document.layout;
  final out = <String>[];
  void walk(int node) {
    if (arena.isElement(node) && !arena.isPseudo(node)) {
      final before = arena.pseudoOf(node, before: true);
      out.add(
        '${arena.atoms.resolve(arena.tagAtom[node])} '
        '${layout.x(node)} ${layout.y(node)} '
        '${layout.width(node)} ${layout.height(node)} '
        '${before != DocumentArena.noNode}',
      );
    }
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      walk(child);
      child = arena.nextSiblingIdx[child];
    }
  }

  walk(0);
  return out;
}

void main() {
  test('the first view styles only what it lays out, and the page ends '
      'up as when everything is styled at once', () {
    final eager = _open(onDemand: false)..pump(800, 600);
    final lazy = _open(onDemand: true);
    lazy.pump(800, 600, visibleBottom: 600);
    var elements = 0;
    for (var node = 0; node < lazy.arena.length; node++) {
      if (lazy.arena.isElement(node)) elements++;
    }
    expect(lazy.styles.stats.nodesStyled, lessThan(elements ~/ 2));
    final last = lazy.byId('s1990');
    expect(lazy.styles.waitsUnstyled(lazy.arena.firstChildIdx[last]), isTrue);
    // The fixed bar at the end of the page is styled, so it shows.
    final bar = lazy.byId('bar');
    expect(lazy.layout.width(bar), greaterThan(0));
    lazy.pump(800, 600);
    expect(_boxes(lazy), _boxes(eager));
  });
}
