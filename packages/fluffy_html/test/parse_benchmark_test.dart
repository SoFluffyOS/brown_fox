import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

String generateDocument(int sections) {
  final buffer = StringBuffer('<!DOCTYPE html><html><head><title>Bench</title>')
    ..write('<style>.card { color: red; }</style></head><body>');
  for (var index = 0; index < sections; index++) {
    buffer.write(
      '<div class="card c$index" id="card-$index">'
      '<h2>Title $index</h2><p>Some <b>bold</b> text &amp; more</p>'
      '<ul><li>one<li>two</ul><button type="button">Go</button></div>\n',
    );
  }
  buffer.write('</body></html>');
  return buffer.toString();
}

void main() {
  test('parses ~10,000 nodes in under 4 ms into a presized arena', () {
    final html = generateDocument(700);
    final source = StringSourceText(html);
    final arena = DocumentArena(AtomTable(), capacity: 32768);
    final parser = HtmlParser(arena);

    for (var warm = 0; warm < 30; warm++) {
      arena.reset();
      parser.parse(source);
    }

    final stopwatch = Stopwatch();
    var best = double.infinity;
    for (var run = 0; run < 15; run++) {
      arena.reset();
      stopwatch
        ..reset()
        ..start();
      parser.parse(source);
      stopwatch.stop();
      final millis = stopwatch.elapsedMicroseconds / 1000;
      if (millis < best) best = millis;
    }
    // ignore: avoid_print
    print(
      'parsed ${arena.length} nodes from ${html.length} chars: '
      '${best.toStringAsFixed(2)} ms best of 15, capacity ${arena.capacity}',
    );

    expect(arena.length, greaterThan(10000));
    expect(arena.capacity, 32768, reason: 'the arena never had to grow');
    expect(best, lessThan(4.0));
  });
}
