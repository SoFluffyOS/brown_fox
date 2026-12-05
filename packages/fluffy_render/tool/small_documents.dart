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
