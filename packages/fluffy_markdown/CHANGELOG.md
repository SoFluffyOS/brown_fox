## 0.1.1

- The README compares speed and memory with other Markdown packages. The code
  is unchanged.

## 0.1.0

First release.

- CommonMark 0.31.2 and GitHub Flavored Markdown: tables, task lists,
  strikethrough, autolinks, footnotes and the tag filter.
- `MarkdownHtml.of` writes a document as HTML.
- `MarkdownFormat` shows Markdown in `fluffy_html_view`, without writing HTML
  in between.
- `MarkdownDocument.update` parses only what changed, for text that streams
  in or is being edited.
- A source map from every element to the Markdown it came from.
