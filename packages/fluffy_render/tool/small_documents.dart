import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const benchWidth = 360.0;
const benchHeight = 800.0;

const benchFormat = MarkdownFormat(rawHtml: false);
const benchTextStyle = TextStyle(
  fontSize: 15,
  height: 1.4,
  color: Color(0xFF202020),
);

/// Replies as an agent writes them in a chat, for the small documents
/// benchmark: mostly a few paragraphs with bold, inline code and links,
/// some with a list, a table, a fenced code block, a quote or a heading.
List<String> chatReplies(int count, {int seed = 1}) => [
  for (var index = 0; index < count; index++) _reply(index * 31 + seed),
];

/// A chat's sheet for its replies, as a phone companion styles them.
const chatStyleSheet = '''
body { overflow-wrap: anywhere; }
body > :first-child { margin-top: 0; }
body > :last-child { margin-bottom: 0; }
p { margin: 0 0 10px; }
ul, ol { margin: 0 0 10px; padding-left: 24px; }
li { margin: 2px 0; }
li > p { margin: 0; }
pre { margin: 4px 0 10px; padding: 0; }
code {
  font-family: "Menlo", monospace;
  font-size: 13px;
  color: rgba(40, 40, 40, 1.000);
  background-color: rgba(240, 240, 240, 1.000);
  border-radius: 4px;
  padding: 1px 4px;
}
blockquote {
  border-left: 3px solid rgba(200, 200, 200, 1.000);
  color: rgba(100, 100, 100, 1.000);
  padding: 0 0 0 12px;
  margin: 0 0 10px;
}
table {
  border-collapse: separate;
  border-spacing: 0;
  border: 1px solid rgba(200, 200, 200, 1.000);
  border-radius: 8px;
  margin: 0 0 10px;
  display: block;
  width: max-content;
  max-width: 100%;
  overflow-x: auto;
  font-size: 14px;
}
th, td {
  overflow-wrap: break-word;
  border-right: 1px solid rgba(200, 200, 200, 1.000);
  border-bottom: 1px solid rgba(200, 200, 200, 1.000);
  padding: 6px 10px;
}
th:last-child, td:last-child { border-right: none; }
tbody tr:last-child td, tbody tr:last-child th { border-bottom: none; }
th { background-color: rgba(245, 245, 245, 1.000); font-weight: 600; }
hr { border: none; border-top: 1px solid rgba(200, 200, 200, 1.000); margin: 12px 0; }
a { color: rgba(0, 110, 230, 1.000); text-decoration: none; }
h1, h2, h3, h4, h5, h6 { font-weight: 600; margin: 16px 0 8px; }
h1 { font-size: 22px; }
h2 { font-size: 18px; }
h3, h4, h5, h6 { font-size: 15px; }
''';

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
  'file',
  'test',
  'frame',
  'the',
  'a',
  'of',
  'and',
  'to',
];

String _sentence(int seed, int length) {
  final words = <String>[];
  for (var index = 0; index < length; index++) {
    final word = _words[(seed * 7 + index * 3 + index * index) % _words.length];
    final decorated = switch ((seed + index) % 11) {
      0 => '**$word**',
      3 => '`${word}_$index()`',
      7 when index > 2 => '[$word](https://example.com/$word)',
      9 => '*$word*',
      _ => word,
    };
    words.add(decorated);
  }
  final text = words.join(' ');
  return '${text[0].toUpperCase()}${text.substring(1)}.';
}

String _paragraph(int seed, int sentences) => [
  for (var index = 0; index < sentences; index++)
    _sentence(seed + index * 5, 7 + (seed + index) % 9),
].join(' ');

String _reply(int seed) {
  final paragraphs = 1 + seed % 3;
  final text = [
    for (var index = 0; index < paragraphs; index++)
      _paragraph(seed + index, 2 + (seed + index) % 3),
  ];
  final extra = switch (seed % 10) {
    5 => [
      for (var item = 0; item < 4; item++)
        '- ${_sentence(seed + item, 5)} with `item_$item`',
    ].join('\n'),
    6 => [
      '| Name | Cost | Notes |',
      '| --- | ---: | --- |',
      for (var row = 0; row < 4; row++)
        '| ${_words[(row + seed) % 20]} | ${row * 3 + seed % 7} ms '
            '| ${_sentence(row + seed, 3)} |',
    ].join('\n'),
    7 => [
      '```dart',
      for (var line = 0; line < 8; line++)
        'final value$line = compute(${line * seed % 97}); // ${_words[line]}',
      '```',
    ].join('\n'),
    8 => [
      '> ${_sentence(seed, 12)}',
      '',
      for (var item = 0; item < 3; item++)
        '${item + 1}. **${_words[item]}**: ${_sentence(seed * 2 + item, 6)}',
    ].join('\n'),
    9 =>
      '### ${_sentence(seed, 3)}\n\nSee [the docs](https://example.com/docs) '
          'and [the source](https://example.com/src/$seed).',
    _ => null,
  };
  return [...text, ?extra].join('\n\n');
}

/// Shows a few replies once, so the views' code is compiled and the shared
/// styles exist before anything is timed.
Future<void> warmViews(
  WidgetTester tester,
  Widget Function(String markdown) view,
) async {
  final controller = ScrollController();
  final replies = chatReplies(30, seed: 11);
  await tester.pumpWidget(
    chatList(replies.length, (index) => view(replies[index]), controller),
  );
  await scrollThrough(tester, controller, down: true);
  controller.dispose();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

/// Jumps through the list a third of the screen at a time and times each
/// frame, in milliseconds. [idle] runs after each frame, untimed, as the
/// app idles between frames.
Future<List<double>> scrollThrough(
  WidgetTester tester,
  ScrollController controller, {
  required bool down,
  Future<void> Function()? idle,
}) async {
  final times = <double>[];
  const step = benchHeight / 3;
  while (true) {
    final position = controller.position;
    final target = switch (down) {
      true => position.pixels + step,
      false => position.pixels - step,
    };
    final done = switch (down) {
      true => position.pixels >= position.maxScrollExtent,
      false => position.pixels <= 0,
    };
    if (done) break;
    final clock = Stopwatch()..start();
    controller.jumpTo(target.clamp(0, position.maxScrollExtent));
    await tester.pump();
    times.add(clock.elapsedMicroseconds / 1000);
    await idle?.call();
  }
  // Lets the views at rest let their documents go, as a second goes by.
  await tester.pump(const Duration(seconds: 2));
  return times;
}

/// Code drawn by a widget, as a chat draws it.
HtmlSlot? chatSlots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(
    Text(element.text, style: const TextStyle(fontFamily: 'monospace')),
  ),
  _ => null,
};

/// A lazy list of [count] rows, row `index` showing [row]'s widget.
Widget chatList(
  int count,
  Widget Function(int index) row,
  ScrollController controller,
) => chatFrame(
  ListView.builder(
    controller: controller,
    itemCount: count,
    itemBuilder: (context, index) =>
        Padding(padding: const EdgeInsets.all(8), child: row(index)),
  ),
);

Widget chatFrame(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(benchWidth, benchHeight)),
    child: DefaultTextStyle(
      style: benchTextStyle,
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => Center(
              child: SizedBox(
                width: benchWidth,
                height: benchHeight,
                child: SelectableRegion(
                  selectionControls: emptyTextSelectionControls,
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

Map<String, double> benchSummary(List<double> values) {
  final sorted = [...values]..sort();
  double at(double share) => sorted[((sorted.length - 1) * share).round()];
  return {
    'count': sorted.length.toDouble(),
    'p50': at(.5),
    'p90': at(.9),
    'max': sorted.last,
    'total': sorted.fold(0, (sum, value) => sum + value),
  };
}

String benchFixed(double value) => value.toStringAsFixed(3);

String benchLine(Map<String, double> summary) =>
    'n ${summary['count']?.round()} p50 ${benchFixed(summary['p50'] ?? 0)} '
    'p90 ${benchFixed(summary['p90'] ?? 0)} max ${benchFixed(summary['max'] ?? 0)} '
    'total ${benchFixed(summary['total'] ?? 0)} ms';
