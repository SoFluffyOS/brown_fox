import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:test/test.dart';

/// The best microseconds a call of [body] takes, warmed, over [runs] runs
/// of [repeat] calls.
double _best(void Function() body, {int repeat = 1, int runs = 10}) {
  for (var index = 0; index < 10; index++) {
    body();
  }
  var best = double.infinity;
  for (var run = 0; run < runs; run++) {
    final clock = Stopwatch()..start();
    for (var index = 0; index < repeat; index++) {
      body();
    }
    final micros = clock.elapsedMicroseconds / repeat;
    if (micros < best) best = micros;
  }
  return best;
}

/// About 100 KB of README Markdown from the corpus.
String _readmes() {
  final buffer = StringBuffer();
  for (final name in [
    'jwasham_coding-interview-university.md',
    'junegunn_fzf.md',
  ]) {
    buffer
      ..write(File('test/corpus/$name').readAsStringSync())
      ..write('\n\n');
  }
  return buffer.toString().substring(0, 100 * 1024);
}

void main() {
  test('builds 100 KB of README Markdown in under 8 ms, faster than '
      'converting it to HTML and parsing that', () {
    final markdown = _readmes();
    final arena = DocumentArena(AtomTable(), capacity: 32 * 1024);
    final document = MarkdownDocument();
    final native = _best(() {
      arena.reset();
      document.build(arena, markdown);
    });
    final htmlArena = DocumentArena(AtomTable(), capacity: 32 * 1024);
    final viaHtml = _best(() {
      final html = md.markdownToHtml(
        markdown,
        extensionSet: md.ExtensionSet.gitHubFlavored,
      );
      htmlArena.reset();
      HtmlParser(htmlArena).parse(StringSourceText(html));
    });
    // ignore: avoid_print
    print(
      'markdown build: ${(native / 1000).toStringAsFixed(2)} ms native, '
      '${(viaHtml / 1000).toStringAsFixed(2)} ms through HTML, '
      '${arena.length} nodes',
    );
    expect(native, lessThan(8000));
    expect(native, lessThan(viaHtml));
  });

  test('an update streaming into a long reply parses its tail alone, '
      'under 0.5 ms', () {
    final head = _readmes().substring(0, 40 * 1024);
    final words = List.filled(400, 'word ').join();
    final arena = DocumentArena(AtomTable(), capacity: 16 * 1024);
    final document = MarkdownDocument()..build(arena, '$head\n\n');
    var end = 0;
    final micros = _best(() {
      end = (end + 4) % words.length;
      document.update(arena, '$head\n\n${words.substring(0, end + 1)}');
    }, repeat: 50);
    // ignore: avoid_print
    print('markdown stream update: ${micros.toStringAsFixed(1)} us');
    expect(micros, lessThan(500));
  });
}
