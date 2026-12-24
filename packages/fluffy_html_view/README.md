<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_html_view/doc/screenshots/banner.webp" alt="fluffy_html_view: HTML and real CSS as a Flutter widget, no WebView" width="100%">
</p>

<h1 align="center">fluffy_html_view</h1>

<p align="center">
  <b>HTML and real CSS as a Flutter widget. No WebView, no JavaScript.</b>
</p>

<p align="center">
  <a href="https://pub.dev/packages/fluffy_html_view"><img src="https://img.shields.io/pub/v/fluffy_html_view?logo=dart" alt="pub package"></a>
  <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_html_view/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/Flutter-3.38%2B-02569B?logo=flutter" alt="Flutter 3.38 or later">
  <a href="https://github.com/sponsors/simonpham"><img src="https://img.shields.io/badge/sponsor-SoFluffy-db61a2" alt="Sponsor"></a>
</p>

<p align="center">
  <a href="#getting-started"><b>Getting started</b></a> · <a href="#your-own-widgets"><b>Your own widgets</b></a> · <a href="#markdown"><b>Markdown</b></a> · <a href="#benchmarks"><b>Benchmarks</b></a>
</p>

<p align="center">
  <a href="https://dartpad.lumide.dev/?package=fluffy_html_view"><img src="https://dartpad.lumide.dev/assets/badges/run-on-lumide-dartpad.svg" alt="Run on Lumide DartPad" width="340" height="72"></a>
</p>

Your app shows content it didn't write: articles, emails, help pages, chat replies. A WebView is heavy, has its own scrolling and doesn't mix with your widgets. Turning tags into widgets works until the page has a style sheet.

**fluffy_html_view** lays the page out as a browser does and draws it as one ordinary widget.

- **Real CSS.** Style sheets, selectors, variables, flexbox, grid, floats and tables, not only inline styles.
- **Part of your app.** It is as tall as its content, scrolls with the page around it, and takes your widgets in place of any element.
- **Safe by default.** Scripts never run, and files on disk are never read.

<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_html_view/doc/screenshots/example.webp" alt="The HTML and CSS of an order email beside the page they draw: a heading, a grid of three items and a table" width="760">
</p>

The page lays itself out again as its width changes:

<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_html_view/doc/screenshots/reflow.webp" alt="The order email going from three columns to one as it narrows" width="480">
</p>

## Getting started

```sh
flutter pub add fluffy_html_view
```

```dart
import 'package:fluffy_html_view/fluffy_html_view.dart';

SingleChildScrollView(
  child: FluffyHtml(
    '<h1>Hello</h1><p>Read <a href="/more">more</a>.</p>',
    css: 'h1 { color: teal }',
    baseUrl: Uri.parse('https://example.com'),
    onTapLink: (url) => openInBrowser(url),
  ),
)
```

Text takes the `DefaultTextStyle` around it, so a page fits your theme before you write any CSS.

## What you get

### Pictures

`<img>`, `srcset`, `<picture>` and CSS `url()` load by themselves: PNG, JPEG, GIF (the first frame), WebP and SVG, from the web, `data:` addresses and your app's assets (`asset:images/fox.png`). SVG is drawn by [fluffy_svg](https://pub.dev/packages/fluffy_svg).

To add headers, use a disk cache or block pictures, pass your own loader:

```dart
Future<Uint8List?> loadImage(Uri uri) => myClient.getBytes(uri);

FluffyHtml(html, loadImage: loadImage)
```

Return `null` and the page shows the picture's `alt` text.

### Your own widgets

Draw a Flutter widget in place of any element: a video player, a chart, a code block with a copy button.

```dart
HtmlSlot? slotFor(HtmlSlotElement element) => switch (element.tag) {
  'video' => HtmlSlot.block(VideoPlayer(element.attribute('src') ?? '')),
  _ => null, // drawn as HTML
};

FluffyHtml(html, slotBuilder: slotFor)
```

`HtmlSlot.block` takes the full width, and `HtmlSlot.inline` sits in a line of text.

### Selection

Put it under a `SelectionArea`, and its text is selected together with the text of the widgets around it.

### Markdown

With [fluffy_markdown](https://pub.dev/packages/fluffy_markdown), the same widget shows Markdown:

```dart
FluffyHtml(text, format: const MarkdownFormat(), css: markdownCss)
```

## Options

| Option | What it does |
|---|---|
| `css` | Your style sheet, under the page's own |
| `textStyle` | The text style, over the ambient one |
| `baseUrl` | What relative links and pictures are resolved against |
| `onTapLink` | Called with the address of a tapped link |
| `slotBuilder` | Picks a widget to draw in place of an element |
| `loadImage` | Loads the pictures |
| `format` | Reads the text as something other than HTML, such as Markdown |
| `shrinkWrap` | As wide as the content, as a chat bubble is |

`FluffyHtml.clearImageCache()` lets go of the pictures kept for every view.

## Benchmarks

Milliseconds to build, lay out and paint a frame, on READMEs as GitHub renders them, without their pictures. Less is better.

| Page | | fluffy_html_view 0.1.0 | flutter_widget_from_html_core 0.18.0 |
|---|---|---:|---:|
| 6 KB | Show it | 5.6 | **4.2** |
| | Add a line, as it streams | **0.39** | 2.4 |
| | Change the width | 5.3 | **0.49** |
| 26 KB | Show it | **23** | **22** |
| | Add a line, as it streams | **0.56** | 7.7 |
| | Change the width | 22 | **3.1** |
| 49 KB | Show it | 49 | **39** |
| | Add a line, as it streams | **0.77** | 16 |
| | Change the width | 38 | **3.8** |

| Memory at rest | fluffy_html_view | flutter_widget_from_html_core |
|---|---:|---:|
| 200 comments kept open, 1 KB each | **35 MB** | 128 MB |
| One 49 KB page | **39 MB** | 42 MB |

It is far ahead on text that grows and on the memory of many small pages, a little behind at showing a page, and much slower when the width changes: to save memory it lets go of its laid-out text once a page is drawn, and makes it again at a new width. For long pages, split the content over a lazy list.

The middle of three rounds, in a release build on an Apple M2 Pro. [All results and how they are measured](https://github.com/SoFluffyOS/brown_fox/blob/develop/benchmarks/html/RESULTS.md). For Markdown, see [the comparison with flutter_markdown_plus and turns](https://github.com/SoFluffyOS/brown_fox/blob/develop/benchmarks/markdown/RESULTS.md).

## What it doesn't do

- Run scripts. A page that builds itself with JavaScript shows empty.
- Play video or audio, or show iframes. Give those a widget with `slotBuilder`.
- Submit forms.

## Platforms

Written for Android, iOS, Linux, macOS, web and Windows. On the web, pictures follow the browser's CORS rules.

## Contributing

Bug reports and ideas are welcome on [GitHub](https://github.com/SoFluffyOS/brown_fox/issues). A small file that shows the problem helps the most.

## Sponsor

If fluffy_html_view saves you time, consider [sponsoring its development](https://github.com/sponsors/simonpham).

## License

MIT. See [LICENSE](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_html_view/LICENSE).

Happy Coding 🦊
