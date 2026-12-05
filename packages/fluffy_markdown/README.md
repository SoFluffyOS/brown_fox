# fluffy_markdown

CommonMark 0.31.2 and GitHub Flavored Markdown built straight into a fluffy
`DocumentArena`, as the elements GitHub's cmark-gfm writes as HTML, without
writing HTML and parsing it again. Pure Dart; depends on `fluffy_core` and
`fluffy_html` alone.

## API

```dart
import 'package:fluffy_markdown/fluffy_markdown.dart';

// One document, updated as its text changes.
final arena = DocumentArena(AtomTable());
final document = MarkdownDocument();          // gfm: true by default
document.build(arena, markdown);              // the whole text
final first = document.update(arena, longer); // first node made again; 0 = whole

// Where nodes come from.
final map = document.sourceMap!;
map.rangeOf(node);          // (start, end) in the Markdown, or null
map.markdownOf(node);       // the Markdown as written, for copy as Markdown
map.nodeAt(offset);         // deepest node there, for scroll sync and clicks
map.blockAt(offset);        // innermost block there, for a cursor highlight
map.sourceOffset(text, i);  // the offset of a character of a text node
```

- `MarkdownDocument` implements `fluffy_html`'s `DocumentBuilder`:
  `build`, then per change `prepareUpdate` (the first node to drop, or
  `noNode` to build whole) and `buildTail`. `update` does both.
- `MarkdownFormat` implements `DocumentFormat`, which makes a
  `MarkdownDocument` per document. `fluffy_render` shows it with
  `HtmlDocumentView(html: markdown, format: const MarkdownFormat())`, slots,
  selection and streaming as for HTML.
- `MarkdownBuilder` is the one-shot builder underneath.

## Many small documents

A chat shows each reply as its own document, in rows a lazy list builds
and drops. Keep one `PreparedDocument` per reply and show it in
`HtmlDocumentView.prepared`:

```dart
final reply = PreparedDocument(
  text: markdown,
  format: const MarkdownFormat(rawHtml: false),
  styleSheet: sheet,
  textStyle: style,         // the whole style: DefaultTextStyle is not read
);
reply.update(longer);       // as it streams: only the changed blocks again
HtmlDocumentView.prepared(reply, slotBuilder: slots); // in the row
reply.dispose();            // when the reply goes; views never dispose it
```

- The document is let go of at rest; the reply keeps what its last view
  drew. A view at the same width, in the same fonts, with its slot widgets
  at the same sizes draws that again without building or laying out. A
  change of text, style or fonts drops it. Pass the same `slotBuilder`
  function every time so the slots it made are reused.
- Replies share parsed sheets, computed styles and measured words.
- `reply.prepare(width: w, viewportHeight: h)` builds and lays out ahead;
  `DocumentPreparer` does it one reply a task while the app is idle
  (`add`, `remove`, `dispose`).

## HTML and selections

`MarkdownHtml.of(markdown)` writes the tree as HTML laid out as cmark-gfm
writes it (a line feed after each block, `<br />`, `<hr />`), for copying a
document as HTML; it parses to the tree cmark-gfm's HTML parses to on every
GFM example and README of the corpus.

`MarkdownSourceMap.markdownBetween(startNode, startOffset, endNode,
endOffset)` gives the Markdown a selection stands for: an end inside
emphasis, a link, code, a code block or a table moves out to its edge
(`word here` of `A *word* here` is `*word* here`), and paragraphs, headings,
quotes and lists are cut where the selection is. fluffy_render's
`HtmlDocumentController.selection` gives the nodes and offsets.

## Marks

A host can mark what Markdown cannot say, such as a mention drawn as a chip,
with two characters of its own around a value, and get an empty element for
it, also when raw HTML shows as text:

```dart
const mentions = MarkdownMarker(
  open: '\uE000',          // one character outside ASCII, not a surrogate
  close: '\uE001',
  tag: 'x-mention',
  attribute: 'data-index', // default data-value
);
HtmlDocumentView(
  html: 'see \uE0000\uE001',
  format: const MarkdownFormat(rawHtml: false, marker: mentions),
);
// <p>see <x-mention data-index="0"></x-mention></p>
```

A mark is read on one line, outside code; one with no close on its line is
text as written. An extended autolink ends before it. The element's source
range is the mark, so `markdownOf` gives the mark back for the host to
replace.

## The tree

The tree is the one a browser makes of cmark-gfm's HTML (`-e footnotes -e
table -e strikethrough -e autolink -e tagfilter -e tasklist --unsafe`):
`pre > code.language-x`, `th`/`td` with `align`, task items as
`li > input[type=checkbox][disabled][checked]`, `del`, footnotes as
`sup.footnote-ref > a#fnref-x[href=#fn-x][data-footnote-ref]` and a closing
`section.footnotes[data-footnotes] > ol > li#fn-x` with `footnote-backref`
links, the tag filter's tags as text. So user agent and host style sheets and
slot builders written for that HTML work unchanged.

Raw HTML, blocks and inline tags, goes through `fluffy_html`'s tree builder on
the same stack of open elements as the Markdown's own elements
(`HtmlParser.beginHosted`, `openElement`, `parseMarkup`): a `<details>` an HTML
block opens holds the Markdown after it until the block that closes it, and a
Markdown paragraph closes what inline HTML left open in it, as the browser
parsing cmark-gfm's output does.

Nodes are `int`s in the arena's lanes; blocks are a table of typed lanes
(`BlockTable`) and each leaf's inlines a reused tree (`InlineTree`), nothing
per node on the heap. Text nodes and attribute values (`href`, `src`, `alt`,
`title`, `start`) are spans of the Markdown wherever the arena reads the span
as Markdown does; a value no span holds, such as `language-dart`, an entity
the arena's decoder does not know or text joined across a blockquote's
markers, is its own string. Every element and text node records the range of
the Markdown it comes from in the arena's `sourceStart`/`sourceEnd` lanes.

## Accuracy

| Suite | Result |
|---|---|
| CommonMark 0.31.2 spec, extensions off | 652 / 652 |
| GFM extension examples (cmark-gfm `spec.txt` and `extensions.txt`) | 53 / 53, and the one that must only not throw |
| cmark-gfm regression examples | 26 / 26 |
| 33 popular READMEs against cmark-gfm 27d942c | 33 / 33 the same tree |

Each compares the tree with the one the expected HTML parses to, normalized
as the spec's tests compare HTML (attributes sorted, whitespace collapsed
outside `<pre>`). The README corpus, with its sources, is in `test/corpus`.

Where Lumide's current path, package:markdown 7.3 with the GitHub extension set,
differs from GitHub on the same inputs: 646 of the 652 CommonMark examples and
41 of the 53 GFM ones agree, 26 of the 33 READMEs. It writes task items
without `disabled`, with `contains-task-list` and `task-list-item` classes,
no space after the box and, in loose items, the box inside the paragraph;
links an e-mail address again inside a link written around it (nested `<a>`);
has no tag filter (`<script>`, `<style>`, `<title>`, `<xmp>` work); writes
`~~~~~one~~~~~` as nested strikethroughs; leaves footnotes without their
`data-footnote-*` and `aria-label` attributes and backrefs; strips the indent
of an HTML block's comment lines; and takes a tag on its own line after a list
as a lazy line of the list. `tool/corpus_diff.dart --markdown` and
`tool/package_markdown_report.dart --show` list them.

## Updates

`update` keeps the nodes of the top-level blocks before the block holding the
first changed line, parses from there again and writes the rest in place of
the old, the new nodes taking the dropped indices (`DocumentArena.truncate`),
so a renderer keeps the styles, boxes and paragraphs of the kept nodes. It
also parses the block before again when the changed line starts a block, which
a changed line may join (a lazy line, a setext underline, a table's delimiter
row), unless the text only grew and a blank line closed that block. It builds
the whole document when link reference definitions or footnote labels change,
when the arena is no longer as a parse left it, and when the first block
changes.

## Benchmarks

One run of `tool/parse_bench.dart` under the bench lock (warm, best of 15),
building into a reset arena, against package:markdown 7.3's HTML with the
GitHub extension set parsed by `fluffy_html`, as Lumide shows Markdown today:

| Document | Native | package:markdown + HTML parse | Nodes native / HTML |
|---|---|---|---|
| chat message, 312 chars | 11.7 us | 88.0 us (7.5x) | 28 / 36 |
| README (ohmyzsh), 23 KB | 0.33 ms | 6.06 ms (18x) | 1004 / 1347 |
| 200 KB of READMEs | 2.55 ms | 38.9 ms (15x) | 7027 / 8747 |

Most of the HTML path is package:markdown's conversion; `fluffy_html`'s parse
of its output alone takes 3.1 us, 0.13 ms and 0.90 ms. The native tree has
no whitespace text between blocks. Text copied out of the source: none for
the message and the README, 28 nodes in the 200 KB document (code blocks in
list items, whose lines are not one span of the source). The block and line
lanes kept for updates: 0.7 KB, 24 KB and 162 KB; the HTML path keeps an
HTML string 15% to 37% longer than the Markdown as its source instead.

Streaming a 6000-token reply four characters at a time into the arena:
an update takes 14 us at the median (p99 27 us, 89 ms for the whole reply)
natively, against 3.7 ms (p99 7.2 ms, 22 s) converting the whole reply to
HTML and parsing its changed tail.

Through `fluffy_render`'s `tool/stream_bench_test.dart` (a selectable chat
view, the same reply), the engine's work per update, parse to paint, is the
same either way, 0.78 ms at the median natively (p99 2.56 ms) against
0.82 ms (p99 2.36 ms) for the HTML; what goes is the host's conversion of the
whole reply to HTML before each update, 2.97 ms on average, so an update
costs about a fifth of what it did.

`test/parse_milestone_test.dart` guards it: 100 KB of README Markdown builds
in under 8 ms and faster than the HTML path, and an update streaming into a
40 KB reply takes under 0.5 ms.

## Limits

- Text spans keep the spaces around a soft line break that cmark-gfm drops
  (`a \n  b` reads `a \n  b`, not `a\nb`), which collapse as cmark-gfm's do
  outside `<pre>`; the line feed cmark-gfm writes after `<br />` is not
  written.
- A footnote referenced only from inside another footnote's definition is
  numbered after those the document references, as definitions are written
  last; cmark-gfm numbers them in document order.
- Raw HTML is parsed per HTML block and per inline tag, with `fluffy_html`'s
  tree builder and its rules: an attribute an HTML block leaves unquoted does
  not run on into the Markdown after it, as it would in cmark-gfm's output.
- The lines of a paragraph before a table keep their `\|` escapes, which
  cmark-gfm takes out.
