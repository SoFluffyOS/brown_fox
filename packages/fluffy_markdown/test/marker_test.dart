import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

const _open = '';
const _close = '';
const _marker = MarkdownMarker(
  open: _open,
  close: _close,
  tag: 'x-mention',
  attribute: 'data-index',
);

String _mark(String value) => '$_open$value$_close';

String _body(String markdown, {bool rawHtml = true}) =>
    markdownBody(markdown, rawHtml: rawHtml, marker: _marker);

void main() {
  test('a mark is an empty element on the line, its value an attribute', () {
    expect(
      _body('see ${_mark('0')} and *${_mark('12')}*\n'),
      '<p>see <x-mention data-index="0"></x-mention> and '
      '<em><x-mention data-index="12"></x-mention></em></p>',
    );
  });

  test('a mark is read when raw HTML shows as text', () {
    expect(
      _body('<b>${_mark('1')}</b>\n', rawHtml: false),
      '<p>&lt;b&gt;<x-mention data-index="1"></x-mention>&lt;/b&gt;</p>',
    );
  });

  test('code keeps a mark as text', () {
    expect(
      _body('`${_mark('0')}`\n\n```\n${_mark('1')}\n```\n'),
      '<p><code>${_mark('0')}</code></p>'
      '<pre><code>${_mark('1')}\n</code></pre>',
    );
  });

  test('a mark left open is text as written', () {
    for (final open in [
      'a ${_open}0 b\n',
      'a ${_open}0\n$_close b\n',
      '`${_open}0`$_close\n',
    ]) {
      expect(_body(open), markdownBody(open));
    }
    expect(
      _body('$_open$_open${'1'}$_close\n'),
      '<p>$_open<x-mention data-index="1"></x-mention></p>',
    );
  });

  test('without a marker its characters are text', () {
    expect(markdownBody('a ${_mark('0')}\n'), '<p>a ${_mark('0')}</p>');
  });

  test('a mark in a quote, a list, a table cell, a link and emphasis', () {
    expect(
      _body('> q ${_mark('a')}\n'),
      '<blockquote><p>q <x-mention data-index="a"></x-mention></p>'
      '</blockquote>',
    );
    expect(
      _body('- i ${_mark('b')}\n'),
      '<ul><li>i <x-mention data-index="b"></x-mention></li></ul>',
    );
    expect(
      _body('| h |\n|---|\n| ${_mark('c')} |\n'),
      '<table><thead><tr><th>h</th></tr></thead><tbody><tr><td>'
      '<x-mention data-index="c"></x-mention></td></tr></tbody></table>',
    );
    expect(
      _body('[l ${_mark('d')}](u) **${_mark('e')}x**\n'),
      '<p><a href="u">l <x-mention data-index="d"></x-mention></a> '
      '<strong><x-mention data-index="e"></x-mention>x</strong></p>',
    );
  });

  test('an autolink ends at a mark', () {
    expect(
      _body('www.a.com${_mark('0')} https://b.c/d${_mark('1')}\n'),
      '<p><a href="http://www.a.com">www.a.com</a>'
      '<x-mention data-index="0"></x-mention> '
      '<a href="https://b.c/d">https://b.c/d</a>'
      '<x-mention data-index="1"></x-mention></p>',
    );
  });

  test('a mark maps to its Markdown, its value a span of it', () {
    final markdown = '> say ${_mark('7')} now\n';
    final arena = DocumentArena(AtomTable(), capacity: 32);
    final document = MarkdownDocument(marker: _marker)..build(arena, markdown);
    final map = document.sourceMap ?? (throw StateError('no map'));
    final tag = arena.atoms.intern('x-mention');
    final mention = [
      for (var node = 0; node < arena.length; node++)
        if (arena.tagAtom[node] == tag) node,
    ].single;

    expect(map.markdownOf(mention), _mark('7'));
    final slot = arena.findAttribute(mention, arena.atoms.intern('data-index'));
    expect(arena.attributeAt(slot), '7');
    expect(arena.attrOverrides[slot], isNull);
  });

  test('marks streamed in update as a whole build makes them', () {
    final markdown =
        'one ${_mark('0')} two\n\n- ${_mark('1')} three ${_mark('2')}\n';
    final arena = DocumentArena(AtomTable(), capacity: 32);
    final document = MarkdownDocument(marker: _marker)..build(arena, '');
    for (var end = 1; end <= markdown.length; end++) {
      document.update(arena, markdown.substring(0, end));
    }
    final streamed = normalizedHtml(arena, document.result?.root ?? 0);

    final whole = DocumentArena(AtomTable(), capacity: 32);
    final built = MarkdownDocument(marker: _marker).build(whole, markdown);
    expect(streamed, normalizedHtml(whole, built.root));
  });

  test('a marker must be one character outside ASCII', () {
    final arena = DocumentArena(AtomTable());
    MarkdownBuilder build(String open) => MarkdownBuilder(
      arena,
      marker: MarkdownMarker(open: open, close: _close, tag: 'x'),
    );
    expect(() => build('@'), throwsArgumentError);
    expect(() => build('ab'), throwsArgumentError);
    expect(() => build('\uD83D'), throwsArgumentError);
    expect(() => build(_close), throwsArgumentError);
  });

  test('formats with the same marker are equal', () {
    expect(
      const MarkdownFormat(marker: _marker),
      const MarkdownFormat(
        marker: MarkdownMarker(
          open: _open,
          close: _close,
          tag: 'x-mention',
          attribute: 'data-index',
        ),
      ),
    );
    expect(
      const MarkdownFormat(marker: _marker) == const MarkdownFormat(),
      isFalse,
    );
  });
}
