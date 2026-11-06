import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

const _caret = '‸';

String _body(String markdown) {
  final arena = DocumentArena(AtomTable(), capacity: 64);
  MarkdownDocument(forEditing: true).build(arena, markdown);
  final html = normalizedHtml(arena, 0);
  return html.substring(
    html.indexOf('<body>') + 6,
    html.indexOf('</body>'),
  );
}

/// The Markdown [marked] reads after [intent], built for editing.
String _edit(String marked, SourceIntent Function(int caret) intent) {
  final caret = marked.indexOf(_caret);
  final markdown = marked.replaceAll(_caret, '');
  final arena = DocumentArena(AtomTable(), capacity: 64);
  final document = MarkdownDocument(forEditing: true)..build(arena, markdown);
  final change = document.change(intent(caret));
  if (change == null) return 'no change';
  final edited = change.applyTo(markdown);
  final at = change.selection?.extent ?? change.mapOffset(caret);
  return '${edited.substring(0, at)}$_caret${edited.substring(at)}';
}

String _enter(String marked) => _edit(marked, (at) => SplitBlock(at, at));

String _type(String marked, String text) =>
    _edit(marked, (at) => ReplaceText(at, at, text));

String _backspace(String marked) =>
    _edit(marked, (at) => JoinBlock(at, backward: true));

String _delete(String marked) =>
    _edit(marked, (at) => JoinBlock(at, backward: false));

void main() {
  group('built for editing, blank lines show the empty paragraphs', () {
    test('a blank line between two others is one', () {
      expect(_body('a\n\nb'), '<p>a</p><p>b</p>');
      expect(_body('a\n\n\nb'), '<p>a</p><p>b</p>');
      expect(_body('a\n\n\n\nb'), '<p>a</p><p><br></p><p>b</p>');
      expect(_body('a\n\n\n\n\nb'), '<p>a</p><p><br></p><p>b</p>');
      expect(_body('a\n\n\n\n\n\nb'), '<p>a</p><p><br></p><p><br></p><p>b</p>');
    });

    test('at the end, the last line after a blank one is one', () {
      expect(_body('a\n'), '<p>a</p>');
      expect(_body('a\n\n'), '<p>a</p><p><br></p>');
      expect(_body('a\n\n\n\n'), '<p>a</p><p><br></p><p><br></p>');
    });

    test('at the start too, and after any block', () {
      expect(_body('\n\na'), '<p><br></p><p>a</p>');
      expect(_body('- a\n\n\n\nb'), '<ul><li>a</li></ul><p><br></p><p>b</p>');
      expect(_body('```\nx\n```\n\n\n\nb'), contains('</pre><p><br></p><p>b'));
    });

    test('not in code, nor when not built for editing', () {
      expect(_body('```\nx\n\n\n\n'), isNot(contains('<br>')));
      final arena = DocumentArena(AtomTable(), capacity: 64);
      MarkdownDocument().build(arena, 'a\n\n\n\nb');
      expect(normalizedHtml(arena, 0), isNot(contains('<br>')));
    });
  });

  group('editing empty paragraphs', () {
    test('Enter at the end of a block makes one, and again another', () {
      expect(_enter('abc‸'), 'abc\n\n‸');
      expect(_enter('abc\n\n‸'), 'abc\n\n\n\n‸');
      expect(_enter('abc‸\n\ndef'), 'abc\n\n‸\n\ndef');
      expect(_enter('abc\n\n‸\n\ndef'), 'abc\n\n\n\n‸\n\ndef');
    });

    test('typing in one makes it a paragraph', () {
      expect(_type('abc\n\n‸\n\ndef', 'x'), 'abc\n\nx‸\n\ndef');
      expect(_type('abc\n\n‸', 'x'), 'abc\n\nx‸');
    });

    test('Backspace and Delete take one away', () {
      expect(_backspace('abc\n\n‸\n\ndef'), 'abc‸\n\ndef');
      expect(_backspace('abc\n\n\n\n‸\n\ndef'), 'abc\n\n‸\n\ndef');
      expect(_delete('abc\n\n‸\n\ndef'), 'abc\n\n‸def');
      expect(_delete('abc‸\n\n\n\ndef'), 'abc‸\n\ndef');
      expect(_backspace('abc\n\n\n\n‸def'), 'abc\n\n‸def');
      expect(_backspace('abc\n\n‸'), 'abc‸');
    });

    test('a caret on one stands in it', () {
      final arena = DocumentArena(AtomTable(), capacity: 64);
      final document = MarkdownDocument(forEditing: true)
        ..build(arena, 'abc\n\n\n\ndef');
      final caret = document.caretAt(5);
      expect(caret, isA<ElementCaret>());
      final node = (caret as ElementCaret).node;
      expect(arena.tagAtom[node], Atoms.p);
    });
  });

  group('a line break at the end of a paragraph', () {
    test('shows its empty line at once', () {
      expect(_body('abc\\\n'), '<p>abc<br>​</p>');
      expect(_body('abc\\\n\ndef'), '<p>abc<br>​</p><p>def</p>');
      expect(_body('- a\\\n'), '<ul><li>a<br>​</li></ul>');
      expect(_body('abc\\'), '<p>abc\\</p>');
      expect(_body('abc\\\\\n'), '<p>abc\\</p>');
    });

    test('takes the caret on its line', () {
      final arena = DocumentArena(AtomTable(), capacity: 64);
      final document = MarkdownDocument(forEditing: true)
        ..build(arena, 'abc\\\n');
      final caret = document.caretAt(5);
      expect(caret, isA<TextCaret>());
      final node = (caret as TextCaret).node;
      expect(arena.textOf(node), '​');
      expect(document.caretOffset(node, 0), 5);
      expect(document.caretOffset(node, 1), 5);
    });

    test('Shift+Enter, typing and Backspace', () {
      expect(_edit('abc‸', (at) => BreakLine(at, at)), 'abc\\\n‸');
      expect(_type('abc\\\n‸', 'd'), 'abc\\\nd‸');
      expect(
        _edit('abc\\\n‸', (at) => ReplaceText(at - 2, at, '')),
        'abc‸',
      );
      expect(_enter('abc\\\n‸'), 'abc\\\n\n\n‸');
    });

    test('inside a quote and a list item, on its prefixed line', () {
      expect(_body('> ab\\\n> '), '<blockquote><p>ab<br>​</p></blockquote>');
      expect(_body('> ab\\\n>'), '<blockquote><p>ab<br>​</p></blockquote>');
      expect(
        _body('> ab\\\n> \n> c'),
        '<blockquote><p>ab<br>​</p><p>c</p></blockquote>',
      );
      expect(
        _body('> - ab\\\n>   '),
        '<blockquote><ul><li>ab<br>​</li></ul></blockquote>',
      );
      expect(_body('ab\\\n>'), '<p>ab\\</p><blockquote></blockquote>');
    });

    test('inside a quote and a list item, takes the caret after the '
        'prefix', () {
      for (final marked in ['> ab‸', '- ab‸', '> - ab‸', '1. ab‸']) {
        final broken = _edit(marked, (at) => BreakLine(at, at));
        final markdown = broken.replaceAll(_caret, '');
        final at = broken.indexOf(_caret);
        expect(at, markdown.length, reason: marked);
        final arena = DocumentArena(AtomTable(), capacity: 64);
        final document = MarkdownDocument(forEditing: true)
          ..build(arena, markdown);
        final caret = document.caretAt(at);
        expect(caret, isA<TextCaret>(), reason: marked);
        final node = (caret as TextCaret).node;
        expect(arena.textOf(node), '​', reason: marked);
        expect(document.caretOffset(node, 0), at, reason: marked);
        expect(
          document.atomNextTo(at, backward: true),
          (markdown.indexOf('\\'), at),
          reason: marked,
        );
        expect(_type(broken, 'd'), '${markdown}d‸', reason: marked);
      }
    });
  });

  test('edits in place and updates keep the tree a whole build makes', () {
    _editsKeepTheTree(Random(5), ['x', '\n', '\n', ' ', '-', '`', '\\']);
  });

  test('in quotes too', () {
    _editsKeepTheTree(Random(7), ['x', '\n', '\n', ' ', '>', '-', '\\']);
  });
}

void _editsKeepTheTree(Random random, List<String> pieces) {
  var text = 'a\n\n\n\nb\n\n';
  final arena = DocumentArena(AtomTable(), capacity: 64);
  final document = MarkdownDocument(forEditing: true)..build(arena, text);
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
    if (document.patch(arena, text) == null) document.update(arena, text);
    final whole = DocumentArena(AtomTable(), capacity: 64);
    MarkdownDocument(forEditing: true).build(whole, text);
    expect(
      normalizedHtml(arena, 0),
      normalizedHtml(whole, 0),
      reason: 'step $step: ${text.replaceAll('\n', r'\n')}',
    );
  }
}
