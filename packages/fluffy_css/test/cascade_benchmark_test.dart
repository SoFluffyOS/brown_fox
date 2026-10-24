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
    final engine = StyleEngine(arena)..addAuthorSheet(_stylesheet());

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
    // Forty levels, each with its own classes, then many leaves below.
    for (var depth = 0; depth < 40; depth++) {
      html.write('<div class="lvl$depth wrap w${depth * 7} x$depth">');
    }
    for (var leaf = 0; leaf < 2000; leaf++) {
      html.write('<p class="leaf item">text $leaf</p>');
    }
    for (var depth = 0; depth < 40; depth++) {
      html.write('</div>');
    }
    html.write('</body></html>');
    final arena = DocumentArena(AtomTable(), capacity: 8192);
    HtmlParser(arena).parse(StringSourceText(html.toString()));
    final css = StringBuffer();
    // None of these ancestors exist, so every one must be turned away.
    for (var rule = 0; rule < 100; rule++) {
      css.write(
        '.missing$rule .item { color: red } .nope$rule .leaf { color: blue }',
      );
    }
    final engine = StyleEngine(arena)..addAuthorSheet(css.toString());
    engine.resolveAll();
    engine.stats.reset();
    engine.resolveAll();
    expect(engine.stats.ancestorChecked, greaterThan(100000));
    expect(engine.stats.bloomRejectionRate, greaterThan(0.95));
  });
}
