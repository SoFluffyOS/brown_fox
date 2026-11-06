import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

void main() {
  const markdown =
      '# Title here\n\nA *word* here and [link](/u) too.\n\n'
      '- one\n- two\n- three\n\n```dart\nx = 1\ny = 2\n```\n\n'
      '| a | b |\n|---|---|\n| cell | d |\n';
  late DocumentArena arena;
  late MarkdownDocument document;

  setUp(() {
    arena = DocumentArena(AtomTable(), capacity: 64);
    document = MarkdownDocument()..build(arena, markdown);
  });

  int offsetOf(String text, {int plus = 0}) {
    final at = markdown.indexOf(text);
    expect(at, greaterThanOrEqualTo(0), reason: text);
    return at + plus;
  }

  group('a range of the Markdown', () {
    test('part of a paragraph keeps emphasis and links', () {
      expect(
        document.htmlOfSource(offsetOf('word', plus: 1), offsetOf('too')),
        '<em>ord</em> here and <a href="/u">link</a> ',
      );
    });

    test('inside one text node is its text', () {
      expect(
        document.htmlOfSource(
          offsetOf('here and', plus: 1),
          offsetOf('here and', plus: 5),
        ),
        'ere ',
      );
    });

    test('a heading cut and the paragraph after it', () {
      expect(
        document.htmlOfSource(
          offsetOf('here\n'),
          offsetOf('here and', plus: 4),
        ),
        '<h1>here</h1><p>A <em>word</em> here</p>',
      );
    });

    test('list items are cut where the range is', () {
      expect(
        document.htmlOfSource(
          offsetOf('one', plus: 1),
          offsetOf('three', plus: 3),
        ),
        '<ul><li>ne</li><li>two</li><li>thr</li></ul>',
      );
    });

    test('lines of code stay a code block', () {
      expect(
        document.htmlOfSource(offsetOf('= 1'), offsetOf('y = 2', plus: 1)),
        '<pre><code class="language-dart">= 1\ny</code></pre>',
      );
    });

    test('table cells keep the table', () {
      final html = document.htmlOfSource(
        offsetOf('b |'),
        offsetOf('cell', plus: 2),
      );
      expect(html, startsWith('<table>'));
      expect(html, contains('<th>b</th>'));
      expect(html, contains('<td>ce</td>'));
    });

    test('an empty range is empty', () {
      expect(document.htmlOfSource(offsetOf('word'), offsetOf('word')), '');
    });
  });

  group('a range of nodes', () {
    (int, int) at(String text) {
      for (var node = 0; node < arena.length; node++) {
        if (arena.isElement(node)) continue;
        final index = arena.textOf(node).indexOf(text);
        if (index >= 0) return (node, index);
      }
      throw StateError('no $text');
    }

    test('is the HTML between its ends', () {
      final (startNode, startOffset) = at('ord');
      final (endNode, endOffset) = at('ink');
      expect(
        document.htmlBetween(
          start: (node: startNode, offset: startOffset),
          end: (node: endNode, offset: endOffset + 1),
        ),
        '<em>ord</em> here and <a href="/u">li</a>',
      );
    });
  });
}
