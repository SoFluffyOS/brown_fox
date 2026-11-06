import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

/// The tree and the source ranges [markdown] builds whole.
(String, List<(int, int)>) _whole(String markdown) {
  final arena = DocumentArena(AtomTable(), capacity: 64);
  MarkdownDocument().build(arena, markdown);
  return (normalizedHtml(arena, 0), _ranges(arena));
}

List<(int, int)> _ranges(DocumentArena arena) => [
  for (var node = 0; node < arena.length; node++)
    (arena.sourceStart[node], arena.sourceEnd[node]),
];

const _markdown = '''
# Title

Some *emphasis*, **strong** and `code` with a [link](https://x.y/z "t").

- one &amp; two
- [ ] task

> quoted \\* text
> on two lines

| a | b |
|---|---|
| c | d |
''';

void main() {
  test('a word typed in place keeps every node and changes its text', () {
    final arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()..build(arena, _markdown);
    final length = arena.length;
    final at = _markdown.indexOf('strong');
    final text = '${_markdown.substring(0, at)}very ${_markdown.substring(at)}';
    final changed = document.patch(arena, text);
    expect(changed, hasLength(1));
    expect(arena.length, length);
    expect(arena.textOf(changed?.first ?? 0), 'very strong');
    final (html, ranges) = _whole(text);
    expect(normalizedHtml(arena, 0), html);
    expect(_ranges(arena), ranges);
    expect(document.sourceMap?.text, text);
  });

  test('a change of the elements is not made in place', () {
    final arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()..build(arena, _markdown);
    final at = _markdown.indexOf('Some');
    final text = '${_markdown.substring(0, at)}*${_markdown.substring(at)}';
    expect(document.patch(arena, '$text*'), isNull);
    expect(document.text, _markdown);
  });

  test(
    'edits in place and updates in turn keep the tree a whole build makes',
    () {
      final random = Random(11);
      const pieces = ['x', ' ', '*', '\n', 'é', '`', '\\', '&'];
      final arena = DocumentArena(AtomTable(), capacity: 64);
      final document = MarkdownDocument()..build(arena, _markdown);
      var text = _markdown;
      var patched = 0;
      for (var step = 0; step < 300; step++) {
        final at = random.nextInt(text.length + 1);
        final removes = random.nextInt(3) == 0 && at < text.length;
        text = switch (removes) {
          true => text.substring(0, at) + text.substring(at + 1),
          false =>
            text.substring(0, at) +
                pieces[random.nextInt(pieces.length)] +
                text.substring(at),
        };
        if (document.patch(arena, text) != null) {
          patched++;
        } else {
          document.update(arena, text);
        }
        final (html, ranges) = _whole(text);
        expect(normalizedHtml(arena, 0), html, reason: 'step $step');
        expect(_ranges(arena), ranges, reason: 'step $step');
      }
      expect(patched, greaterThan(50));
    },
  );
}
