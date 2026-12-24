<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_markdown/doc/screenshots/banner.webp" alt="fluffy_markdown: GitHub Flavored Markdown, parsed as GitHub parses it" width="100%">
</p>

<h1 align="center">fluffy_markdown</h1>

<p align="center">
  <b>GitHub Flavored Markdown, parsed as GitHub parses it. Built for text that keeps changing.</b>
</p>

<p align="center">
  <a href="https://pub.dev/packages/fluffy_markdown"><img src="https://img.shields.io/pub/v/fluffy_markdown?logo=dart" alt="pub package"></a>
  <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_markdown/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/Dart-3.10%2B-0175C2?logo=dart" alt="Dart 3.10 or later">
  <a href="https://github.com/sponsors/simonpham"><img src="https://img.shields.io/badge/sponsor-SoFluffy-db61a2" alt="Sponsor"></a>
</p>

<p align="center">
  <a href="#getting-started"><b>Getting started</b></a> · <a href="#streaming-replies"><b>Streaming</b></a> · <a href="#benchmarks"><b>Benchmarks</b></a> · <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_markdown/doc/internals.md"><b>Internals</b></a>
</p>

<p align="center">
  <a href="https://dartpad.lumide.dev/?package=fluffy_markdown"><img src="https://dartpad.lumide.dev/assets/badges/run-on-lumide-dartpad.svg" alt="Run on Lumide DartPad" width="340" height="72"></a>
</p>

Most Markdown parsers turn the whole text into HTML, or into widgets, every time. That's fine for a page that never changes. In a chat reply arriving a word at a time, or an editor's preview, every keystroke pays for the whole document.

**fluffy_markdown** builds the document directly and, when the text changes, parses only what changed.

- **Correct.** It passes all 652 CommonMark examples and all 53 of GitHub's extensions, and gives the same result as GitHub's own parser on 32 popular READMEs.
- **Fast.** A 23 KB README parses in a third of a millisecond, about 20 times faster than going through `package:markdown`.
- **Made for streaming.** Adding a few characters to a long reply takes about 20 microseconds.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_markdown/doc/screenshots/document-dark.webp">
    <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_markdown/doc/screenshots/document.webp" alt="A rendered document with a heading, a table, a task list, a code block and a quote" width="560">
  </picture>
</p>

## Getting started

To show Markdown in Flutter, add it with [fluffy_html_view](https://pub.dev/packages/fluffy_html_view):

```sh
flutter pub add fluffy_markdown fluffy_html_view
```

```dart
import 'package:fluffy_html_view/fluffy_html_view.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';

FluffyHtml(
  text,
  format: const MarkdownFormat(),
  css: markdownCss,
  onTapLink: (url) => openInBrowser(url),
)
```

`markdownCss` is a plain style sheet that suits light and dark themes. Add your own rules after it, or leave it out and write your own.

Without Flutter, this package doesn't draw anything, but it turns Markdown into HTML, on a server or anywhere Dart runs:

```dart
final html = MarkdownHtml.of('# Hello'); // <h1>Hello</h1>
```

## What you get

### Everything GitHub reads

Tables, task lists, strikethrough, footnotes, links without brackets, and HTML inside Markdown. Dangerous tags such as `<script>` show as text, as on GitHub. `MarkdownFormat(rawHtml: false)` shows all HTML as text.

### Streaming replies

Give the widget the longer text as it arrives. What is already on screen is kept, and only the end is parsed and laid out.

<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_markdown/doc/screenshots/streaming.webp" alt="A document appearing as its Markdown streams in" width="480">
</p>

### Back to the source

Every element knows which part of the Markdown it came from. Use it to copy a selection as Markdown, keep an editor and its preview scrolled together, or highlight the block under the cursor.

```dart
final arena = DocumentArena(AtomTable()); // from fluffy_core
final document = MarkdownDocument()..build(arena, text);
document.sourceMap?.markdownOf(node); // '**bold**'
```

### Your own marks

`MarkdownMarker` puts an element of your own in the text, such as a mention or a chip, and `slotBuilder` in fluffy_html_view draws a widget for it.

## Benchmarks

### Accuracy

| Suite | fluffy_markdown | package:markdown 7.3 |
|---|---:|---:|
| CommonMark 0.31.2 | **652 / 652** | 646 / 652 |
| GitHub's extensions | **53 / 53** | 41 / 53 |
| Popular READMEs, compared with GitHub's parser | **32 / 32** | 25 / 32 |

### Speed

Against `package:markdown` 7.3 with GitHub's extensions, whose HTML is then parsed into the same kind of document. Less is better.

| | fluffy_markdown | package:markdown |
|---|---:|---:|
| Chat message, 312 characters | **5.5 µs** | 104 µs |
| README, 23 KB | **0.33 ms** | 7.6 ms |
| READMEs, 200 KB | **2.3 ms** | 47 ms |
| One step of a streamed 6,000-token reply | **0.02 ms** | 4.6 ms |

Compiled Dart on an Apple M2 Pro. `tool/parse_bench.dart` in the repository runs it. Most of the other path's time is `package:markdown` itself: parsing its HTML takes 3 µs, 0.14 ms and 0.9 ms of the first three rows.

### On screen

Drawn by [fluffy_html_view](https://pub.dev/packages/fluffy_html_view), in milliseconds a frame, and the memory the app holds at rest. Less is better.

| | fluffy_markdown | flutter_markdown_plus 1.1.0 | turns 0.1.1+2 |
|---|---:|---:|---:|
| Show a 21 KB README | 23 | **21** | 23 |
| Each word of a 24 KB reply, as it streams | 1.1 | 10 | **0.67** |
| Change the width of a 21 KB README | 22 | **1.8** | **1.8** |
| Memory of 200 chat messages kept open | **43 MB** | 182 MB | 190 MB |

A new width is slower because fluffy_html_view lets go of its laid-out text once a page is drawn, to save memory. turns doesn't draw Markdown itself, so flutter_markdown_plus draws the blocks it finds. [All results, with their parsing speed and accuracy](https://github.com/SoFluffyOS/brown_fox/blob/develop/benchmarks/markdown/RESULTS.md).

## Platforms

Parsing and HTML output are pure Dart, so they run wherever Dart does: servers, command-line tools and the web. Showing Markdown on screen needs Flutter and [fluffy_html_view](https://pub.dev/packages/fluffy_html_view).

## Contributing

Bug reports and ideas are welcome on [GitHub](https://github.com/SoFluffyOS/brown_fox/issues). A small file that shows the problem helps the most.

## Sponsor

If fluffy_markdown saves you time, consider [sponsoring its development](https://github.com/sponsors/simonpham).

## License

MIT. See [LICENSE](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_markdown/LICENSE). The alert icons are GitHub's Octicons (MIT); the same file has the notices.

Happy Coding 🦊
