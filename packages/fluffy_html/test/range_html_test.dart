import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

int textNode(DocumentArena arena, String data) {
  for (var node = 0; node < arena.length; node++) {
    if (arena.tagAtom[node] == Atoms.text && arena.textOf(node) == data) {
      return node;
    }
  }
  fail('no text node "$data"');
}

int element(DocumentArena arena, int tag) {
  for (var node = 0; node < arena.length; node++) {
    if (arena.tagAtom[node] == tag) return node;
  }
  fail('no element');
}

String between(String html, (String, int) from, (String, int) to) {
  final (arena, _) = parseHtml(html);
  return RangeHtml.of(
    arena,
    start: (node: textNode(arena, from.$1), offset: from.$2),
    end: (node: textNode(arena, to.$1), offset: to.$2),
  );
}

void main() {
  group('inside one block', () {
    test('part of one text node is that text alone', () {
      expect(
        between('<p>Hello world</p>', ('Hello world', 2), ('Hello world', 7)),
        'llo w',
      );
    });

    test('text across inline elements keeps them, cut at the ends', () {
      expect(
        between('<p>Hello <b>bold</b> world</p>', ('Hello ', 2), (' world', 3)),
        'llo <b>bold</b> wo',
      );
    });

    test('an end inside an element closes it', () {
      expect(
        between(
          '<p>see <em>some <b>deep</b> text</em> here</p>',
          ('see ', 1),
          ('deep', 2),
        ),
        'ee <em>some <b>de</b></em>',
      );
    });

    test('part of a link stays a link', () {
      expect(
        between(
          '<p>go <a href="/x?a=1&amp;b=2">link text</a> on</p>',
          ('link text', 2),
          ('link text', 6),
        ),
        '<a href="/x?a=1&amp;b=2">nk t</a>',
      );
    });

    test('text across a link keeps the link whole where the selection '
        'passes it', () {
      expect(
        between('<p>go <a href="/x">link</a> on</p>', ('go ', 1), (' on', 2)),
        'o <a href="/x">link</a> o',
      );
    });

    test('markup in text is escaped', () {
      expect(
        between(
          '<p>a &lt;b&gt; &amp; c</p>',
          ('a <b> & c', 0),
          ('a <b> & c', 9),
        ),
        'a &lt;b&gt; &amp; c',
      );
    });
  });

  group('across blocks', () {
    test('partial paragraphs keep their elements', () {
      expect(
        between(
          '<p>one two</p><p>three four</p><p>five six</p>',
          ('one two', 4),
          ('five six', 4),
        ),
        '<p>two</p><p>three four</p><p>five</p>',
      );
    });

    test('a heading and the paragraph after it', () {
      expect(
        between(
          '<h2>Title here</h2><p>Body text</p>',
          ('Title here', 6),
          ('Body text', 4),
        ),
        '<h2>here</h2><p>Body</p>',
      );
    });

    test('list items keep the list, the first and last cut', () {
      expect(
        between(
          '<ul><li>alpha</li><li>beta</li><li>gamma</li></ul>',
          ('alpha', 2),
          ('gamma', 3),
        ),
        '<ul><li>pha</li><li>beta</li><li>gam</li></ul>',
      );
    });

    test('an ordered list keeps where it starts', () {
      expect(
        between(
          '<ol start="3"><li>one</li><li>two</li></ol>',
          ('one', 1),
          ('two', 2),
        ),
        '<ol start="3"><li>ne</li><li>tw</li></ol>',
      );
    });

    test('inside one list item there is no list', () {
      expect(
        between(
          '<ul><li>alpha beta</li></ul>',
          ('alpha beta', 6),
          ('alpha beta', 10),
        ),
        'beta',
      );
    });

    test('table rows keep the table', () {
      final html = between(
        '<table><thead><tr><th>h1</th><th>h2</th></tr></thead>'
        '<tbody><tr><td>a</td><td>b</td></tr></tbody></table>',
        ('h2', 0),
        ('a', 1),
      );
      expect(html, startsWith('<table>'));
      expect(html, endsWith('</table>'));
      expect(html, contains('<th>h2</th>'));
      expect(html, contains('<td>a</td>'));
      expect(html, isNot(contains('h1')));
      expect(html, isNot(contains('>b<')));
    });

    test('a quote keeps its quote', () {
      expect(
        between(
          '<blockquote><p>first line</p><p>second line</p></blockquote>',
          ('first line', 6),
          ('second line', 6),
        ),
        '<blockquote><p>line</p><p>second</p></blockquote>',
      );
    });
  });

  group('code', () {
    test('lines of a code block stay in a code block', () {
      expect(
        between(
          '<pre><code class="language-dart">one\ntwo\nthree\n</code></pre>',
          ('one\ntwo\nthree\n', 2),
          ('one\ntwo\nthree\n', 10),
        ),
        '<pre><code class="language-dart">e\ntwo\nth</code></pre>',
      );
    });

    test('inline code stays code', () {
      expect(
        between(
          '<p>use <code>foo(bar)</code> now</p>',
          ('foo(bar)', 0),
          ('foo(bar)', 3),
        ),
        '<code>foo</code>',
      );
    });

    test('code across paragraphs keeps the code span whole where passed', () {
      expect(
        between(
          '<p>use <code>foo</code> now</p><p>and more</p>',
          ('use ', 0),
          ('and more', 3),
        ),
        '<p>use <code>foo</code> now</p><p>and</p>',
      );
    });
  });

  group('element points', () {
    test('a picture as the end is included', () {
      final (arena, _) = parseHtml('<p>a <img src="i.png" alt="pic"></p>');
      expect(
        RangeHtml.of(
          arena,
          start: (node: textNode(arena, 'a '), offset: 0),
          end: (node: element(arena, Atoms.img), offset: 0),
        ),
        'a <img src="i.png" alt="pic">',
      );
    });

    test('a rule as the end closes the range after it', () {
      final (arena, _) = parseHtml('<p>a</p><hr><p>b</p>');
      expect(
        RangeHtml.of(
          arena,
          start: (node: textNode(arena, 'a'), offset: 0),
          end: (node: element(arena, Atoms.hr), offset: 0),
        ),
        '<p>a</p><hr>',
      );
    });

    test('an element as the start is taken whole', () {
      final (arena, _) = parseHtml(
        '<p>a</p><pre><code>x = 1</code></pre><p>b</p>',
      );
      expect(
        RangeHtml.of(
          arena,
          start: (node: element(arena, Atoms.pre), offset: 0),
          end: (node: textNode(arena, 'b'), offset: 1),
        ),
        '<pre><code>x = 1</code></pre><p>b</p>',
      );
    });

    test('a checkbox keeps its state', () {
      final (arena, _) = parseHtml(
        '<ul><li><input type="checkbox" checked disabled> done</li></ul>',
      );
      final html = RangeHtml.of(
        arena,
        start: (node: element(arena, Atoms.input), offset: 0),
        end: (node: textNode(arena, ' done'), offset: 5),
      );
      expect(html, contains('<input type="checkbox" checked disabled>'));
      expect(html, endsWith(' done'));
    });
  });

  group('left out', () {
    test('scripts and styles are not copied', () {
      expect(
        between(
          '<p>a</p><script>var x;</script><style>p{}</style><p>b</p>',
          ('a', 0),
          ('b', 1),
        ),
        '<p>a</p><p>b</p>',
      );
    });

    test('an empty range is empty', () {
      expect(between('<p>abc</p>', ('abc', 1), ('abc', 1)), '');
    });

    test('attributes outside the safe few are dropped', () {
      expect(
        between(
          '<p>x <a href="/u" onclick="evil()" style="color:red" id="i">go</a></p>',
          ('go', 0),
          ('go', 2),
        ),
        '<a href="/u">go</a>',
      );
    });
  });
}
