// Streams a long Markdown reply into an HtmlDocumentView a token at a time,
// as a chat shows an agent's answer, and prints what each update costs the
// engine by how long the reply has grown.
//
//   ../../tool/mem_cap.sh flock -o ${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock \
//     flutter test tool/stream_bench_test.dart
//
// STREAM_TOKENS sets the reply's length (default 6000 tokens of 4
// characters), STREAM_OUT a file the samples are written to as JSON lines;
// STREAM_SELECTABLE=0 leaves out the selection region a chat puts around
// each reply; STREAM_FORMAT=markdown gives the view the Markdown itself,
// built by fluffy_markdown, in place of the HTML package:markdown makes.
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

void main() {
  final tokens = int.tryParse(Platform.environment['STREAM_TOKENS'] ?? '');
  final reply = streamedReply(tokens ?? 6000);
  final selectable = Platform.environment['STREAM_SELECTABLE'] != '0';
  final native = Platform.environment['STREAM_FORMAT'] == 'markdown';

  testWidgets(
    'streams a reply',
    timeout: const Timeout(Duration(minutes: 30)),
    (
      tester,
    ) async {
      final samples = <({int length, int htmlLength, double micros})>[];
      final convertClock = Stopwatch();
      markup.value = '';
      await tester.pumpWidget(_page(selectable: selectable, native: native));
      for (var count = 1; count <= reply.length; count++) {
        convertClock.start();
        final markdown = reply.take(count).join();
        final html = switch (native) {
          true => markdown,
          false => md.markdownToHtml(
            markdown,
            extensionSet: md.ExtensionSet.gitHubFlavored,
          ),
        };
        convertClock.stop();
        final clock = Stopwatch()..start();
        markup.value = html;
        await tester.pump();
        clock.stop();
        samples.add((
          length: count,
          htmlLength: html.length,
          micros: clock.elapsedMicroseconds.toDouble(),
        ));
      }
      _report(samples, convertClock.elapsedMicroseconds / reply.length);
      final out = Platform.environment['STREAM_OUT'];
      if (out != null) {
        File(out).writeAsStringSync(
          [
            for (final sample in samples)
              jsonEncode({
                'tokens': sample.length,
                'html': sample.htmlLength,
                'us': sample.micros,
              }),
          ].join('\n'),
        );
      }
    },
  );
}

/// The markup the page shows, which each update sets.
final ValueNotifier<String> markup = ValueNotifier('');

/// A chat's page: the reply in a scroll view, in a selection region unless
/// [selectable] is false. The overlay is made once; the view follows
/// [markup].
Widget _page({required bool selectable, required bool native}) {
  Widget view(BuildContext context, String html, Widget? child) =>
      HtmlDocumentView(
        html: html,
        format: switch (native) {
          true => const MarkdownFormat(),
          false => null,
        },
        styleSheet:
            'pre { padding: 8px } table { border-collapse: collapse } '
            'td, th { border: 1px solid #ccc; padding: 2px 6px }',
        slotBuilder: _slots,
      );
  final page = ValueListenableBuilder(valueListenable: markup, builder: view);
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(700, 900)),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => SingleChildScrollView(
                child: switch (selectable) {
                  true => SelectableRegion(
                    selectionControls: emptyTextSelectionControls,
                    child: page,
                  ),
                  false => page,
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Code and diagrams drawn by widgets, as a chat draws them; one builder
/// for every update, as a host that keeps its factory passes.
HtmlSlot? _slots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(
    Text(element.text, style: const TextStyle(fontFamily: 'monospace')),
  ),
  _ => null,
};

void _report(
  List<({int length, int htmlLength, double micros})> samples,
  double convertMicros,
) {
  const bucket = 1000;
  final buckets = <int, List<double>>{};
  for (final sample in samples) {
    buckets
        .putIfAbsent((sample.length - 1) ~/ bucket, () => [])
        .add(sample.micros / 1000);
  }
  String fixed(double value) => value.toStringAsFixed(2);
  stdout.writeln(
    'STREAM markdown conversion ${fixed(convertMicros / 1000)} ms/update',
  );
  for (final MapEntry(key: index, value: list) in buckets.entries) {
    list.sort();
    double at(double share) => list[((list.length - 1) * share).round()];
    final over = list.where((ms) => ms > 4).length;
    stdout.writeln(
      'STREAM tokens ${index * bucket + 1}-${(index + 1) * bucket}: '
      'p50 ${fixed(at(.5))} p90 ${fixed(at(.9))} p99 ${fixed(at(.99))} '
      'max ${fixed(list.last)} ms, over 4 ms $over of ${list.length}',
    );
  }
  final all = [for (final sample in samples) sample.micros / 1000]..sort();
  final total = all.fold(0.0, (sum, ms) => sum + ms);
  stdout.writeln(
    'STREAM all: p50 ${fixed(all[all.length ~/ 2])} '
    'p99 ${fixed(all[((all.length - 1) * .99).round()])} '
    'total ${fixed(total / 1000)} s',
  );
}

/// A reply of [count] tokens of four characters: headings, paragraphs,
/// lists, code, tables, quotes and diagrams in turn, as an agent writes.
List<String> streamedReply(int count) {
  final text = StringBuffer();
  var section = 0;
  while (text.length < count * 4) {
    text.write(_section(section++));
  }
  final all = text.toString();
  return [
    for (var start = 0; start < count * 4; start += 4)
      all.substring(start, start + 4),
  ];
}

const _words = [
  'layout',
  'engine',
  'paragraph',
  'stream',
  'token',
  'arena',
  'style',
  'block',
  'render',
  'selection',
  'widget',
  'parse',
  'node',
  'cascade',
  'reply',
  'agent',
  'update',
  'tail',
  'measure',
  'frame',
];

String _sentence(int seed, int length) {
  final words = [
    for (var index = 0; index < length; index++)
      _words[(seed * 7 + index * 3 + index * index) % _words.length],
  ];
  final first = words.first;
  return '${first[0].toUpperCase()}${first.substring(1)} '
      '${words.skip(1).join(' ')}.';
}

String _section(int index) {
  final heading = '## Part ${index + 1}: ${_sentence(index, 4)}\n\n';
  final paragraph = [
    for (var line = 0; line < 4; line++) _sentence(index + line, 9 + line * 2),
  ].join(' ');
  final body = switch (index % 5) {
    0 => [
      for (var item = 0; item < 5; item++)
        '- ${_sentence(index + item, 6)} with `code_$item`',
    ].join('\n'),
    1 => [
      '```dart',
      for (var line = 0; line < 10; line++)
        '  final value$line = compute(${line * index}); // ${_words[line]}',
      '```',
    ].join('\n'),
    2 => [
      '| Name | Cost | Notes |',
      '| --- | ---: | --- |',
      for (var row = 0; row < 5; row++)
        '| ${_words[row + index % 10]} | ${row * 3 + index} ms '
            '| ${_sentence(row + index, 4)} |',
    ].join('\n'),
    3 => [
      for (var item = 0; item < 4; item++)
        '${item + 1}. **${_words[item]}**: ${_sentence(index * 2 + item, 8)}',
    ].join('\n'),
    _ => [
      '> ${_sentence(index, 12)}',
      '',
      '```mermaid',
      'graph TD',
      for (var edge = 0; edge < 4; edge++)
        '  ${_words[edge]} --> ${_words[edge + 1]}',
      '```',
    ].join('\n'),
  };
  return '$heading$paragraph\n\n$body\n\n';
}
