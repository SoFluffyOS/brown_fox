// Times building Markdown into an arena, natively and through the HTML a
// chat converts it to, for a chat message, a README and a 200 KB document,
// and a reply streamed in a token at a time. Run it under the bench lock:
//
//   ../../tool/mem_cap.sh flock -o ${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock \
//     dart run tool/parse_bench.dart
import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:markdown/markdown.dart' as md;

const String _message = '''
Sure! Here's how to **read a file** in Dart with `dart:io`:

```dart
final text = await File('notes.txt').readAsString();
print(text.length);
```

- It reads the whole file at once.
- For large files, use `openRead()` and a stream instead.

See [the docs](https://api.dart.dev/dart-io/File-class.html) for more.
''';

String _corpus(String name) => File('test/corpus/$name').readAsStringSync();

/// A document of about [size] characters from the corpus' READMEs.
String _large(int size) {
  final names = [
    'yt-dlp_yt-dlp.md',
    'jwasham_coding-interview-university.md',
    'junegunn_fzf.md',
  ];
  final buffer = StringBuffer();
  var index = 0;
  while (buffer.length < size) {
    buffer
      ..write(_corpus(names[index++ % names.length]))
      ..write('\n\n');
  }
  return buffer.toString().substring(0, size);
}

/// The best microseconds per run of [body], [runs] runs of [repeat] calls
/// each, after [warm] warm-up calls.
double _best(
  void Function() body, {
  int repeat = 1,
  int runs = 15,
  int warm = 20,
}) {
  for (var index = 0; index < warm; index++) {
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

String _fixed(double value) => value.toStringAsFixed(1);

void _compare(String label, String markdown, {required int repeat}) {
  final arena = DocumentArena(AtomTable(), capacity: 1024);
  final builder = MarkdownBuilder(arena);
  final native = _best(() {
    arena.reset();
    builder.build(markdown);
  }, repeat: repeat);
  // What the builder keeps for updates: its block and line lanes.
  final blockBytes =
      builder.blocks.length * (17 * 4 + 1) + builder.blocks.lineLength * 12;
  final nodes = arena.length;
  final overrides = arena.textOverrides.length;
  final copied = arena.textOverrides.values.fold(
    0,
    (sum, text) => sum + text.length,
  );
  final values = arena.attrOverrides.length;
  final htmlArena = DocumentArena(AtomTable(), capacity: 1024);
  var htmlLength = 0;
  final convert = _best(() {
    htmlLength = md
        .markdownToHtml(markdown, extensionSet: md.ExtensionSet.gitHubFlavored)
        .length;
  }, repeat: repeat);
  final html =
      '<!doctype html>${md.markdownToHtml(markdown, extensionSet: md.ExtensionSet.gitHubFlavored)}';
  final parse = _best(() {
    htmlArena.reset();
    HtmlParser(htmlArena).parse(StringSourceText(html));
  }, repeat: repeat);
  stdout.writeln(
    'BENCH $label ${markdown.length} chars: native ${_fixed(native)} us, '
    'package:markdown + HTML parse ${_fixed(convert + parse)} us '
    '(convert ${_fixed(convert)}, parse ${_fixed(parse)}), '
    '${((convert + parse) / native).toStringAsFixed(1)}x; '
    'nodes $nodes native / ${htmlArena.length} HTML; '
    'text copied $overrides nodes $copied chars, $values attribute values; '
    'HTML string $htmlLength chars; block lanes $blockBytes bytes',
  );
}

/// Streams [reply] in four-character tokens: each update natively, and
/// through the HTML path's conversion and tail parse.
void _stream(String reply) {
  final arena = DocumentArena(AtomTable(), capacity: 1024);
  final document = MarkdownDocument()..build(arena, '');
  final nativeMicros = <double>[];
  var whole = 0;
  for (var end = 4; end <= reply.length; end += 4) {
    final text = reply.substring(0, end);
    final clock = Stopwatch()..start();
    final cut = document.update(arena, text);
    nativeMicros.add(clock.elapsedMicroseconds.toDouble());
    if (cut == 0) whole++;
  }
  final htmlArena = DocumentArena(AtomTable(), capacity: 1024);
  final htmlMicros = <double>[];
  HtmlParseResult? result;
  for (var end = 4; end <= reply.length; end += 4) {
    final clock = Stopwatch()..start();
    final html =
        '<!doctype html>${md.markdownToHtml(reply.substring(0, end), extensionSet: md.ExtensionSet.gitHubFlavored)}';
    final source = StringSourceText(html);
    final previous = result;
    final cut = switch (previous) {
      null => DocumentArena.noNode,
      final parsed => TailCut.find(
        htmlArena,
        parsed.root,
        htmlArena.sourceOf(parsed.bufferId) ?? source,
        source,
      ),
    };
    if (previous == null || cut == DocumentArena.noNode) {
      htmlArena.reset();
      result = HtmlParser(htmlArena).parse(source);
    } else {
      final open = <int>[
        for (
          var node = htmlArena.parentIdx[cut];
          node != DocumentArena.noNode;
          node = htmlArena.parentIdx[node]
        )
          node,
      ].reversed.toList();
      final offset = htmlArena.sourceStart[cut];
      htmlArena
        ..truncate(cut)
        ..replaceSource(previous.bufferId, source);
      (HtmlParser(htmlArena)..resume(
            source,
            buffer: previous.bufferId,
            offset: offset,
            open: open,
          ))
          .finish();
    }
    htmlMicros.add(clock.elapsedMicroseconds.toDouble());
  }
  String summary(List<double> micros) {
    final sorted = [...micros]..sort();
    double at(double share) => sorted[((sorted.length - 1) * share).round()];
    final total = micros.fold(0.0, (sum, value) => sum + value);
    return 'p50 ${_fixed(at(.5))} p90 ${_fixed(at(.9))} p99 ${_fixed(at(.99))} '
        'us, total ${(total / 1000).toStringAsFixed(0)} ms';
  }

  stdout
    ..writeln(
      'BENCH stream ${reply.length ~/ 4} tokens native: ${summary(nativeMicros)}, '
      'built whole $whole times',
    )
    ..writeln(
      'BENCH stream ${reply.length ~/ 4} tokens HTML path: ${summary(htmlMicros)}',
    );
}

void main() {
  _compare('message', _message, repeat: 200);
  _compare('readme', _corpus('ohmyzsh_ohmyzsh.md'), repeat: 10);
  _compare('large', _large(200 * 1024), repeat: 1);
  final reply = StringBuffer();
  while (reply.length < 24000) {
    reply
      ..write(_message)
      ..write('\n| a | b |\n|---|---|\n| 1 | 2 |\n\n> quoted\n\n');
  }
  _stream(reply.toString().substring(0, 24000));
}
