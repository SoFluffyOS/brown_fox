import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

const _caret = '‸';
const _open = '«';
const _close = '»';

/// [marked] built, with its caret `‸` or selection `«…»` read out.
(MarkdownDocument, DocumentArena, int, int) _build(String marked) {
  final caret = marked.indexOf(_caret);
  final open = marked.indexOf(_open);
  final markdown = marked
      .replaceAll(_caret, '')
      .replaceAll(_open, '')
      .replaceAll(_close, '');
  final (start, end) = switch (caret) {
    >= 0 => (caret, caret),
    _ => (open, marked.indexOf(_close) - 1),
  };
  final arena = DocumentArena(AtomTable(), capacity: 16);
  final document = MarkdownDocument()..build(arena, markdown);
  return (document, arena, start, end);
}

/// The Markdown [marked] reads after [intent], with its new caret marked.
String _edit(String marked, SourceIntent Function(int start, int end) intent) {
  final (document, _, start, end) = _build(marked);
  final change = document.change(intent(start, end));
  if (change == null) return 'no change';
  final edited = change.applyTo(document.text);
  final selection = change.selection;
  if (selection == null) return edited;
  final (:base, :extent) = selection;
  if (base == extent) {
    return '${edited.substring(0, base)}$_caret${edited.substring(base)}';
  }
  return '${edited.substring(0, base)}$_open'
      '${edited.substring(base, extent)}$_close${edited.substring(extent)}';
}

String _type(String marked, String text) =>
    _edit(marked, (start, end) => ReplaceText(start, end, text));

String _enter(String marked) =>
    _edit(marked, (start, end) => SplitBlock(start, end));

String _backspace(String marked) =>
    _edit(marked, (start, _) => JoinBlock(start, backward: true));

String _delete(String marked) =>
    _edit(marked, (start, _) => JoinBlock(start, backward: false));

/// The text node whose data is [data].
int _text(DocumentArena arena, String data) {
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node) && arena.textOf(node) == data) return node;
  }
  throw StateError('no text "$data"');
}

int _element(DocumentArena arena, int tag) {
  for (var node = 0; node < arena.length; node++) {
    if (arena.isElement(node) && arena.tagAtom[node] == tag) return node;
  }
  throw StateError('no element $tag');
}

/// The Markdown with a caret where text typed at [index] of the text node
/// [data] goes.
String _caretAt(String markdown, String data, int index) {
  final (document, arena, _, _) = _build(markdown);
  final offset = document.caretOffset(_text(arena, data), index);
  if (offset == null) return 'none';
  return '${markdown.substring(0, offset)}$_caret${markdown.substring(offset)}';
}

void main() {
  group('where typed text goes', () {
    test('inside emphasis at its end, the form of the character before', () {
      expect(_caretAt('a *word* rest', ' rest', 0), 'a *word‸* rest');
      expect(_caretAt('a *word* rest', 'word', 4), 'a *word‸* rest');
      expect(_caretAt('a **bold**', 'bold', 2), 'a **bo‸ld**');
    });

    test('at the start of a line, the form of the character after', () {
      expect(_caretAt('*word* rest', 'word', 0), '*‸word* rest');
      expect(_caretAt('`code` rest', 'code', 0), '`‸code` rest');
    });

    test('outside a link at either end', () {
      expect(_caretAt('a [link](u) b', 'link', 4), 'a [link](u)‸ b');
      expect(_caretAt('a [link](u) b', ' b', 0), 'a [link](u)‸ b');
      expect(_caretAt('[link](u) b', 'link', 0), '‸[link](u) b');
      expect(_caretAt('a [link](u) b', 'link', 2), 'a [li‸nk](u) b');
    });

    test('after a hard break, on the next line', () {
      expect(_caretAt('one  \ntwo', 'two', 0), 'one  \n‸two');
      expect(_caretAt('one\\\ntwo', 'two', 0), 'one\\\n‸two');
    });

    test('escapes and entities are one character each', () {
      final (document, arena, _, _) = _build('a \\* b &amp; c');
      final star = _text(arena, '* b & c');
      expect(document.characterRange(star, 0), (2, 4));
      expect(document.characterRange(star, 4), (7, 12));
      expect(document.caretOffset(star, 5), 12);
    });
  });

  group('carets shown', () {
    test('a text caret takes the character before it', () {
      final (document, arena, _, _) = _build('a *word* rest');
      final word = _text(arena, 'word');
      expect(document.caretAt(7), TextCaret(word, 4));
      expect(document.caretAt(3), TextCaret(word, 0));
      expect(document.caretAt(1), TextCaret(_text(arena, 'a '), 1));
    });

    test('an empty item is an element caret, a blank line a gap', () {
      final (document, arena, _, _) = _build('- a\n- \n\npara\n\n\n\nend');
      final items = [
        for (var node = 0; node < arena.length; node++)
          if (arena.isElement(node) && arena.tagAtom[node] == Atoms.li) node,
      ];
      expect(document.caretAt(6), ElementCaret(items[1]));
      final paragraph = arena.parentIdx[_text(arena, 'para')];
      expect(document.caretAt(14), GapCaret(paragraph));
    });
  });

  group('typing', () {
    test('goes in where the caret is', () {
      expect(_type('ab‸c', 'X'), 'abX‸c');
      expect(_type('a *word‸* rest', 's'), 'a *words‸* rest');
      expect(
        _type('| a | b |\n|---|---|\n| c‸ | d |', 'X'),
        '| a | b |\n|---|---|\n| cX‸ | d |',
      );
    });

    test('over a selection keeps the marks around it', () {
      expect(_type('a *«word»* b', 'X'), 'a *X‸* b');
      expect(_type('a «*word*» b', 'X'), 'a X‸ b');
      expect(_type('«ab»c', ''), '‸c');
    });

    test('deleting all of emphasis takes its marks', () {
      expect(_type('a *«b»* c', ''), 'a ‸ c');
      expect(_type('a [«li»](u) c', ''), 'a ‸ c');
    });

    test('deleting part of emphasis keeps them', () {
      expect(_type('a *w«or»d* c', ''), 'a *w‸d* c');
      expect(_type('a *wo«rd* c»d', ''), 'a *wo‸*d');
    });

    test('an escaped mark goes with its backslash', () {
      expect(_type('a«\\*»b', ''), 'a‸b');
    });

    test('a selection across blocks joins them', () {
      expect(_type('a«b\n\nc»d', ''), 'a‸d');
      expect(_type('a«b\n\n## c»d', 'X'), 'aX‸d');
      expect(_type('- a«b\n- c»d', ''), '- a‸d');
    });

    test('across a quote\'s lines', () {
      expect(_type('> a«b\n> c»d', ''), '> a‸d');
    });

    test('pasted lines stay in the quote or item', () {
      expect(_type('> a‸', 'x\ny'), '> ax\n> y‸');
      expect(_type('- a‸', 'x\ny'), '- ax\n  y‸');
    });

    test('a space where one would not show is not typed', () {
      expect(_type('a ‸b', ' '), 'no change');
      expect(_type('a‸ b', ' '), 'a ‸ b');
      expect(_type('‸ab', ' '), 'no change');
      expect(_type('ab\n‸cd', ' '), 'no change');
      expect(_type('- ‸a', ' '), 'no change');
      expect(_type('a‸b', ' '), 'a ‸b');
      expect(_type('ab‸', ' '), 'ab ‸');
      expect(_type('`a ‸b`', ' '), '`a  ‸b`');
      expect(_type('```\na ‸b\n```', ' '), '```\na  ‸b\n```');
    });

    test('on the line after a block, a block of its own', () {
      expect(_type('abc\n\n‸', 'x'), 'abc\n\nx‸');
      expect(_type('- a\n- b\n‸', 'x'), '- a\n- b\n\nx‸');
    });
  });

  group('Enter', () {
    test('splits a paragraph', () {
      expect(_enter('ab‸cd'), 'ab\n\n‸cd');
      expect(_enter('ab ‸ cd'), 'ab\n\n‸cd');
      expect(_enter('abcd‸'), 'abcd\n\n‸');
    });

    test('closes the emphasis it breaks and opens it again', () {
      expect(_enter('*ab‸cd*'), '*ab*\n\n*‸cd*');
      expect(_enter('**a *b‸c* d**'), '**a *b***\n\n***‸c* d**');
      expect(_enter('*ab*‸ cd'), '*ab*\n\n‸cd');
      expect(_enter('x *ab‸*'), 'x *ab*\n\n‸');
    });

    test('goes on in a new item, numbered, unchecked', () {
      expect(_enter('- a‸'), '- a\n- ‸');
      expect(_enter('- a‸b\n- c'), '- a\n- ‸b\n- c');
      expect(_enter('1. a‸'), '1. a\n2. ‸');
      expect(_enter('- [x] a‸'), '- [x] a\n- [ ] ‸');
      expect(_enter('- a\n  - b‸'), '- a\n  - b\n  - ‸');
      expect(_enter('> - a‸'), '> - a\n> - ‸');
    });

    test('in an empty item leaves the list or the level', () {
      expect(_enter('- a\n- ‸'), '- a\n\n‸');
      expect(_enter('- a\n  - b\n  - ‸'), '- a\n  - b\n- ‸');
    });

    test('ends a heading in a paragraph', () {
      expect(_enter('# Title‸\n\nnext'), '# Title\n\n‸\n\nnext');
      expect(_enter('# Ti‸tle'), '# Ti\n\n‸tle');
    });

    test('goes on in a quote, and leaves it on an empty line', () {
      expect(_enter('> ab‸'), '> ab\n>\n> ‸');
      expect(_enter('> ab\n>\n> ‸'), '> ab\n\n‸');
    });

    test('breaks the line in code', () {
      expect(_enter('```\nab‸\n```'), '```\nab\n‸\n```');
    });
  });

  group('Shift+Enter', () {
    test('breaks the line with a backslash', () {
      expect(_edit('ab‸cd', BreakLine.new), 'ab\\\n‸cd');
      expect(_edit('- ab‸', BreakLine.new), '- ab\\\n  ‸');
      expect(_edit('> ab‸', BreakLine.new), '> ab\\\n> ‸');
    });
  });

  group('Backspace at a block start', () {
    test('joins a paragraph to the one before', () {
      expect(_backspace('foo\n\n‸bar'), 'foo‸bar');
      expect(_backspace('# foo\n\n‸bar'), '# foo‸bar');
      expect(_backspace('‸first'), 'no change');
    });

    test('makes a heading a paragraph', () {
      expect(_backspace('## ‸Head'), '‸Head');
    });

    test('takes a box, then the item out a level, then out of the list', () {
      expect(_backspace('- [ ] ‸a'), '- ‸a');
      expect(_backspace('- a\n  - ‸b'), '- a\n- ‸b');
      expect(_backspace('- a\n- ‸b\n- c'), '- a\n\n‸b\n\n- c');
    });

    test('takes a quote\'s first paragraph out', () {
      expect(_backspace('> ‸a\n> b'), '‸a\nb');
    });

    test('removes a rule before', () {
      expect(_backspace('a\n\n---\n\n‸b'), 'a\n\n\n‸b');
    });

    test('goes back from a line of its own', () {
      expect(_backspace('abc\n\n‸'), 'abc‸');
    });
  });

  group('Delete at a block end', () {
    test('joins the next block', () {
      expect(_delete('foo‸\n\nbar'), 'foo‸bar');
      expect(_delete('- a‸\n- b'), '- a‸b');
      expect(_delete('last‸'), 'no change');
    });
  });

  group('Tab', () {
    test('moves items in under the one before, and out again', () {
      expect(
        _edit('- a\n- b‸', (start, end) => IndentItems(start, end)),
        '- a\n  - b‸',
      );
      expect(
        _edit(
          '- a\n  - b‸',
          (start, end) => IndentItems(start, end, outdent: true),
        ),
        '- a\n- b‸',
      );
      expect(
        _edit('- a‸', (start, end) => IndentItems(start, end)),
        'no change',
      );
      expect(
        _edit('1. a\n2. b‸\n   more', (start, end) => IndentItems(start, end)),
        '1. a\n   2. b‸\n      more',
      );
    });
  });

  group('task boxes', () {
    test('toggle', () {
      final (document, arena, _, _) = _build('- [ ] a\n- [x] b');
      final boxes = [
        for (var node = 0; node < arena.length; node++)
          if (arena.isElement(node) && arena.tagAtom[node] == Atoms.input) node,
      ];
      final first = document.change(ToggleTask(boxes[0]));
      expect(first?.applyTo(document.text), '- [x] a\n- [x] b');
      final second = document.change(ToggleTask(boxes[1]));
      expect(second?.applyTo(document.text), '- [ ] a\n- [ ] b');
      expect(
        document.change(ToggleTask(_element(arena, Atoms.ul))),
        isNull,
      );
    });
  });

  group('pictures and boxes', () {
    test('stand for the Markdown that makes them', () {
      const markdown = 'a ![x](y.png) b\n\n- [ ] task\n  - [x] inner';
      final (document, arena, _, _) = _build(markdown);
      final image = _element(arena, Atoms.img);
      expect(document.characterRange(image, 0), (2, 13));
      final boxes = [
        for (var node = 0; node < arena.length; node++)
          if (arena.isElement(node) && arena.tagAtom[node] == Atoms.input) node,
      ];
      expect(document.characterRange(boxes[0], 0), (19, 23));
      final inner = markdown.lastIndexOf('[x]');
      expect(document.characterRange(boxes[1], 0), (inner, inner + 4));
      expect(document.characterRange(_element(arena, Atoms.ul), 0), isNull);
    });

    test('are found next to a caret', () {
      final (document, _, _, _) = _build('a ![x](y.png) b\\\nc\n\n- [ ] t');
      expect(document.atomNextTo(13, backward: true), (2, 13));
      expect(document.atomNextTo(2, backward: false), (2, 13));
      expect(document.atomNextTo(2, backward: true), isNull);
      expect(document.atomNextTo(17, backward: true), (15, 17));
      expect(document.atomNextTo(26, backward: true), (22, 26));
    });

    test('go when their Markdown is deleted', () {
      expect(
        _edit('- «[ ] »task', (start, end) => ReplaceText(start, end, '')),
        '- ‸task',
      );
      expect(
        _edit('a «![x](y.png)» b', (start, end) => ReplaceText(start, end, '')),
        'a ‸ b',
      );
    });
  });

  group('code blocks edited as code', () {
    int? offset(String markdown, int index) {
      final (document, arena, _, _) = _build(markdown);
      return document.codeOffset(_element(arena, Atoms.pre), index);
    }

    test('map each place of the code to the Markdown', () {
      expect(offset('```\nab\ncd\n```', 0), 4);
      expect(offset('```\nab\ncd\n```', 3), 7);
      expect(offset('```\nab\ncd\n```', 5), 9);
      expect(offset('> ```\n> ab\n> cd\n> ```', 3), 13);
      expect(offset('> ```\n> ab\n> cd\n> ```', 5), 15);
      expect(offset('```\n```', 0), 4);
      expect(offset('    code', 4), 8);
    });

    test('a line typed in a quote stays in it', () {
      expect(
        _edit('> ```\n> ab‸\n> ```', (at, _) => ReplaceText(at, at, '\nc')),
        '> ```\n> ab\n> c‸\n> ```',
      );
    });
  });
}
