import 'dart:io';
import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

/// The tree [markdown] builds whole.
String _whole(String markdown) {
  final arena = DocumentArena(AtomTable(), capacity: 64);
  final result = MarkdownDocument().build(arena, markdown);
  return normalizedHtml(arena, result.root);
}

/// Whether the arena's nodes are in pre-order with exact subtree sizes, as
/// a parse leaves them.
void _expectLinear(DocumentArena arena) {
  var expected = 0;
  void visit(int node) {
    expect(node, expected, reason: 'node out of pre-order');
    expected++;
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      expect(arena.parentIdx[child], node);
      visit(child);
      child = arena.nextSiblingIdx[child];
    }
    expect(arena.subtreeSize[node], expected - node, reason: 'size of $node');
  }

  visit(0);
  expect(expected, arena.length);
}

const String _chat = '''
Here is a plan for the **refactor**, with a [link][docs] and a footnote[^1].

1. Read the `config` file:

   ```dart
   final config = Config.load('app.yaml');
   print(config);
   ```

2. Check the table:

   | Name | Value |
   |:-----|------:|
   | a    | 1     |
   | b    | 2     |

- [x] done
- [ ] todo, see www.example.com and mail@example.com
  > quoted *text*
  > over lines

<details>
<summary>More</summary>

Hidden **markdown** inside.

</details>

Setext heading
--------------

    indented code
    block

[docs]: https://example.com/docs "Docs"

[^1]: The note, with ~~strike~~.
''';

void main() {
  final corpus = [
    _chat,
    for (final name in ['facebook_react.md', 'BurntSushi_ripgrep.md'])
      File('test/corpus/$name').readAsStringSync(),
  ];

  test('streaming a document in pieces keeps the tree a whole build makes', () {
    for (final markdown in corpus) {
      final arena = DocumentArena(AtomTable(), capacity: 64);
      final document = MarkdownDocument()..build(arena, '');
      var kept = 0;
      for (var end = 1; end <= markdown.length; end += 13) {
        final text = markdown.substring(0, end);
        final cut = document.update(arena, text);
        if (cut > 0) kept++;
        expect(
          normalizedHtml(arena, 0),
          _whole(text),
          reason: 'after ${text.length} characters',
        );
        _expectLinear(arena);
      }
      document.update(arena, markdown);
      expect(normalizedHtml(arena, 0), _whole(markdown));
      expect(kept, greaterThan(0));
    }
  });

  test('streaming a character at a time through every kind of block', () {
    const markdown =
        'Para\n\n1. one\n\n2. two\n\n- a\n\n* b\n\nText\n===\n\n'
        '# h\n#x\n\n| a |\n|---|\n| 1 |\nrow\n\n> q\nlazy\n\n'
        '```\ncode\n```\n\n- [ ] task\n  more\n\n<div>\n\n*in*\n\n'
        '</div>\n\n[^n] and [l]\n\n[^n]: note\n\n[l]: /url\n';
    final arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()..build(arena, '');
    for (var end = 1; end <= markdown.length; end++) {
      final text = markdown.substring(0, end);
      document.update(arena, text);
      expect(normalizedHtml(arena, 0), _whole(text), reason: text);
      _expectLinear(arena);
    }
  });

  test('edits anywhere keep the tree a whole build makes', () {
    final random = Random(7);
    const pieces = [
      '\n',
      '\n\n',
      '*',
      '`',
      '|',
      '- ',
      '> ',
      '#',
      'x',
      '[^1]',
      '\n---\n',
      '```\n',
    ];
    for (final markdown in corpus) {
      final arena = DocumentArena(AtomTable(), capacity: 64);
      final document = MarkdownDocument()..build(arena, markdown);
      var text = markdown;
      for (var step = 0; step < 120; step++) {
        final at = random.nextInt(text.length + 1);
        final removes = random.nextBool();
        final next = switch (removes && at < text.length) {
          true => text.substring(0, at) + text.substring(at + 1),
          false =>
            text.substring(0, at) +
                pieces[random.nextInt(pieces.length)] +
                text.substring(at),
        };
        text = next;
        document.update(arena, text);
        expect(normalizedHtml(arena, 0), _whole(text), reason: 'step $step');
        _expectLinear(arena);
      }
    }
  });

  test('appending to the last block parses that block alone again', () {
    final arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()
      ..build(arena, '# Title\n\nFirst paragraph.\n\nSecond');
    final heading = arena.length;
    final cut = document.update(
      arena,
      '# Title\n\nFirst paragraph.\n\nSecond one',
    );
    expect(cut, greaterThan(0));
    expect(cut, lessThan(heading));
    expect(arena.textContent(0).contains('Second one'), isTrue);
  });

  test('a new link definition builds the document whole', () {
    final arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()..build(arena, '[a]\n\ntext\n\n');
    final cut = document.update(arena, '[a]\n\ntext\n\n[a]: /url\n');
    expect(cut, 0);
    expect(normalizedHtml(arena, 0), _whole('[a]\n\ntext\n\n[a]: /url\n'));
  });
}
