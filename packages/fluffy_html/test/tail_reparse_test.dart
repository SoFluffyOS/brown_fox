import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

/// Every lane a parse writes, node by node, with attributes and classes.
List<String> _lanes(DocumentArena arena) => [
  for (var node = 0; node < arena.length; node++)
    [
      arena.atoms.resolve(arena.tagAtom[node]),
      arena.parentIdx[node],
      arena.firstChildIdx[node],
      arena.lastChildIdx[node],
      arena.nextSiblingIdx[node],
      arena.prevSiblingIdx[node],
      arena.subtreeSize[node],
      arena.sourceStart[node],
      arena.sourceLength[node],
      arena.sourceEnd[node],
      arena.classAtoms(node).map(arena.atoms.resolve).join('.'),
      arena.idAtom[node],
      for (
        var slot = arena.firstAttr[node];
        slot != DocumentArena.noNode;
        slot = arena.attrNext[slot]
      )
        '${arena.atoms.resolve(arena.attrName[slot])}=${arena.attributeAt(slot)}',
      if (arena.tagAtom[node] == Atoms.text) arena.textOf(node),
    ].join(' '),
];

/// Parses [before], then [after] from where [TailCut] cuts it; returns the
/// arena, the cut, and how many nodes kept their place.
(DocumentArena, int) _reparse(String before, String after) {
  final (arena, result) = parseHtml(before);
  final old = StringSourceText(before);
  final source = StringSourceText(after);
  final cut = TailCut.find(arena, result.root, old, source);
  if (cut == DocumentArena.noNode) return (arena, cut);
  final open = <int>[
    for (
      var node = arena.parentIdx[cut];
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    )
      node,
  ].reversed.toList();
  final offset = arena.sourceStart[cut];
  arena
    ..truncate(cut)
    ..replaceSource(result.bufferId, source);
  HtmlParser(arena)
    ..resume(source, buffer: result.bufferId, offset: offset, open: open)
    ..finish();
  return (arena, cut);
}

void _expectSameAsWhole(String before, String after, {int? keeps}) {
  final (arena, cut) = _reparse(before, after);
  expect(cut, isNot(DocumentArena.noNode), reason: 'no cut for $after');
  final (whole, _) = parseHtml(after);
  expect(_lanes(arena), _lanes(whole), reason: after);
  expect(arena.isLinear, isTrue);
  if (keeps != null) expect(cut, keeps);
}

void main() {
  test('a growing paragraph keeps the blocks before it', () {
    _expectSameAsWhole(
      '<!doctype html><p>one</p>\n<p>tw',
      '<!doctype html><p>one</p>\n<p>two and more</p>\n',
      // #document, doctype, html, head, body, p, "one", "\n".
      keeps: 8,
    );
  });

  test('code, lists and tables that grow are parsed again from their '
      'start', () {
    const head =
        '<!doctype html><h2 id="a">Title</h2>\n<p>x <code>y</code></p>\n';
    for (final (before, after) in [
      (
        '<pre><code class="language-dart">a\n</code></pre>\n',
        '<pre><code class="language-dart">a\nb &amp; c\n</code></pre>\n',
      ),
      (
        '<ul>\n<li>a</li>\n</ul>\n',
        '<ul>\n<li>a</li>\n<li>b <em>c</em></li>\n</ul>\n',
      ),
      (
        '<table>\n<thead>\n<tr>\n<th>A</th>\n</tr>\n</thead>\n</table>\n',
        '<table>\n<thead>\n<tr>\n<th>A</th>\n</tr>\n</thead>\n<tbody>\n'
            '<tr>\n<td>1</td>\n</tr>\n</tbody>\n</table>\n',
      ),
      ('<p>a', '<p>ab</p>\n<blockquote>\n<p>q</p>\n</blockquote>\n'),
    ]) {
      _expectSameAsWhole('$head$before', '$head$after');
    }
  });

  test('text the next tag ended is kept, text at the end is not', () {
    _expectSameAsWhole('<p>a</p>tail', '<p>a</p>tail and more');
    _expectSameAsWhole('<p>a</p>text<p>b', '<p>a</p>text<p>bc');
  });

  test('an element another tag closed is parsed again with it', () {
    // <div> closed the paragraph; <del> would not have.
    _expectSameAsWhole('<p>a<div>b</div>', '<p>a<del>b</del>');
    _expectSameAsWhole('<P>a</P><p>b', '<P>a</P><p>bc');
  });

  test('a block that closed formatting before its end tag is parsed '
      'again, the text after it set in that formatting', () {
    _expectSameAsWhole('<div><b>x</div><p>a', '<div><b>x</div><p>ab');
    _expectSameAsWhole('<p><a>x</p>y<p>a', '<p><a>x</p>y<p>ab');
  });

  test('markup that shrinks or changes early is parsed again from there', () {
    _expectSameAsWhole('<p>a</p><p>b</p>', '<p>a</p>');
    _expectSameAsWhole('<h1>A</h1><p>b</p>', '<h1>B</h1><p>b</p>');
  });

  test('a change in the head cuts nothing', () {
    final (_, cut) = _reparse(
      '<style>p{}</style><p>a</p>',
      '<style>q{}</style><p>a</p>',
    );
    expect(cut, DocumentArena.noNode);
  });

  test('a document script or style made out of order cuts nothing', () {
    final (arena, result) = parseHtml('<p>a</p><p>b</p>');
    arena.createElement(Atoms.div);
    expect(
      TailCut.find(
        arena,
        result.root,
        const StringSourceText('<p>a</p><p>b</p>'),
        const StringSourceText('<p>a</p><p>bc</p>'),
      ),
      DocumentArena.noNode,
    );
  });
}
