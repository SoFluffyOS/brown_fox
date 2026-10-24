import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

String _document(int sections) {
  final buffer = StringBuffer('<html><head></head><body>');
  for (var index = 0; index < sections; index++) {
    buffer.write(
      '<div class="card c${index % 12}" id="card-$index">'
      '<h2 class="title">Title $index</h2><p class="text">Some <b>bold</b> text</p>'
      '<ul class="list"><li class="item">one<li class="item">two</ul>'
      '<button class="btn">Go</button></div>',
    );
  }
  buffer.write('</body></html>');
  return buffer.toString();
}

String _stylesheet() {
  final css = StringBuffer(
    '.card { padding: 8px; border: 1px solid #ccc }'
    '.title { font-size: 20px } .text { color: #333 } .item { margin: 2px }'
    '.btn { padding: 4px 8px; background: #eee }'
    '.card:hover { color: red }',
  );
  for (var index = 0; index < 150; index++) {
    css.write('.panel$index .card .title { color: red }');
    css.write('.nav$index ul li a { color: blue }');
    css.write('.sidebar$index > .item span { margin: 1px }');
  }
  css.write('.c3 .title { color: green } .c4 .list .item { color: purple }');
  return css.toString();
}

void main() {
  test('styles ~10,000 nodes in under 3 ms with 95%+ Bloom rejections', () {
    final arena = DocumentArena(AtomTable(), capacity: 32768);
    final parser = HtmlParser(arena);
    parser.parse(StringSourceText(_document(700)));
    // Every element, as the milestone counts them, not only the top.
    final engine = StyleEngine(arena)
      ..styleOnDemand = false
      ..addAuthorSheet(_stylesheet());

    for (var warm = 0; warm < 20; warm++) {
      engine.resolveAll();
    }
    engine.stats.reset();
    engine.resolveAll();
    final stats = engine.stats;
    final rate = stats.bloomRejectionRate;

    var best = double.infinity;
    final stopwatch = Stopwatch();
    for (var run = 0; run < 15; run++) {
      stopwatch
        ..reset()
        ..start();
      engine.resolveAll();
      stopwatch.stop();
      final millis = stopwatch.elapsedMicroseconds / 1000;
      if (millis < best) best = millis;
    }
    // ignore: avoid_print
    print(
      'styled ${arena.length} nodes in ${best.toStringAsFixed(2)} ms best of 15; '
      'candidates ${stats.candidates}, ancestor-checked ${stats.ancestorChecked}, '
      'bloom-rejected ${stats.bloomRejected}, rate ${(rate * 100).toStringAsFixed(1)}%, '
      'pool ${engine.pool.length} styles',
    );

    expect(arena.length, greaterThan(10000));
    expect(rate, greaterThan(0.95));
    expect(best, lessThan(3.0));
  });

  test('the ancestor filter stays selective on a deeply nested page', () {
    final html = StringBuffer('<html><body>');
    // Forty levels, each with its own classes, then many leaves below, each
    // with a class of its own so none shares a chain with another.
    for (var depth = 0; depth < 40; depth++) {
      html.write('<div class="lvl$depth wrap w${depth * 7} x$depth">');
    }
    for (var leaf = 0; leaf < 2000; leaf++) {
      html.write('<p class="leaf item u$leaf">text $leaf</p>');
    }
    for (var depth = 0; depth < 40; depth++) {
      html.write('</div>');
    }
    html.write('</body></html>');
    final arena = DocumentArena(AtomTable(), capacity: 8192);
    final css = StringBuffer();
    // None of these ancestors exist, so every one must be turned away.
    for (var rule = 0; rule < 100; rule++) {
      css.write(
        '.missing$rule .item { color: red } .nope$rule .leaf { color: blue }',
      );
    }
    // A rule naming each leaf's own class keeps their chains apart.
    for (var leaf = 0; leaf < 2000; leaf++) {
      css.write('.u$leaf { color: green }');
    }
    // Every element, as the milestone counts them, not only the top.
    final engine = StyleEngine(arena)
      ..styleOnDemand = false
      ..addAuthorSheet(css.toString());
    HtmlParser(arena).parse(StringSourceText(html.toString()));
    // Matches are kept per chain, so only the first pass does the work.
    engine.resolveAll();
    expect(engine.stats.ancestorChecked, greaterThan(100000));
    // Over a hundred names sit on the path, so a fifth of the filter's bits
    // are set and a rule asking one name passes by chance that often.
    expect(engine.stats.bloomRejectionRate, greaterThan(0.6));
  });

  test('rules reading attributes and positions are matched once per chain', () {
    final arena = DocumentArena(AtomTable(), capacity: 32768);
    HtmlParser(arena).parse(StringSourceText(_linkedDocument(1300)));
    // Every element, as the milestone counts them, not only the top.
    final engine = StyleEngine(arena)
      ..styleOnDemand = false
      ..addAuthorSheet(_linkedStylesheet());

    final cold = Stopwatch()..start();
    engine.resolveAll();
    cold.stop();
    final firstPass = engine.stats.candidates;

    var warm = double.infinity;
    final stopwatch = Stopwatch();
    for (var run = 0; run < 15; run++) {
      engine.stats.reset();
      stopwatch
        ..reset()
        ..start();
      engine.resolveAll();
      stopwatch.stop();
      final millis = stopwatch.elapsedMicroseconds / 1000;
      if (millis < warm) warm = millis;
    }
    final repeated = engine.stats.candidates;
    // ignore: avoid_print
    print(
      'linked page: ${arena.length} nodes, cold ${cold.elapsedMicroseconds / 1000} ms '
      '($firstPass candidates), warm ${warm.toStringAsFixed(2)} ms '
      '($repeated candidates)',
    );

    expect(arena.length, greaterThan(10000));
    // Repeats of one structure cost about one repeat's matching.
    expect(firstPass, lessThan(arena.length));
    // Only the rule joined by `+` is still matched element by element.
    expect(repeated, lessThanOrEqualTo(1300));
    expect(warm, lessThan(20.0));
    expect(cold.elapsedMilliseconds, lessThan(100));
  });
}

String _linkedDocument(int rows) {
  final buffer = StringBuffer('<html><body><ul class="menu">');
  for (var index = 0; index < rows; index++) {
    buffer.write(
      '<li class="entry"><a href="${switch (index % 3) {
        0 => 'http://example.test/$index',
        1 => '/local/$index',
        _ => '#frag',
      }}" title="t$index" data-n="$index">link $index</a>'
      '<span class="badge">new</span><span class="note">n</span>'
      '<input type="checkbox"${index.isEven ? ' checked' : ''}></li>',
    );
  }
  buffer.write('</ul></body></html>');
  return buffer.toString();
}

String _linkedStylesheet() {
  final css = StringBuffer(
    '.menu > li:first-child { margin-top: 0 } '
    '.menu > li:nth-child(odd) { background: #eee } '
    '.menu li a[href^="http"] { color: green } '
    '.menu li a:not([href^="http"]) { color: blue } '
    '.menu li a:hover { color: red } '
    '.menu li:last-child .note { display: none } '
    '.entry input:checked + .badge { color: gold } '
    '.entry span:first-of-type { font-weight: bold } '
    '[data-n] { cursor: pointer } ',
  );
  for (var index = 0; index < 120; index++) {
    css.write('.panel$index .entry a[title="t$index"] { color: #00$index }');
    css.write('.nav$index li:nth-child(3n+$index) span { margin: 1px }');
  }
  return css.toString();
}
