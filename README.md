<h1 align="center">brown_fox</h1>

<p align="center">
  <b>A web engine in Dart: HTML, CSS, JavaScript, SVG and Markdown for Flutter, without a WebView.</b>
</p>

<p align="center">
  <a href="https://github.com/SoFluffyOS/brown_fox/stargazers"><img src="https://img.shields.io/github/stars/SoFluffyOS/brown_fox?logo=github" alt="GitHub stars"></a>
  <img src="https://img.shields.io/badge/Dart-3.10%2B-0175C2?logo=dart" alt="Dart 3.10 or later">
  <img src="https://img.shields.io/badge/Flutter-3.38%2B-02569B?logo=flutter" alt="Flutter 3.38 or later">
  <a href="https://github.com/sponsors/simonpham"><img src="https://img.shields.io/badge/sponsor-SoFluffy-db61a2" alt="Sponsor"></a>
</p>

<p align="center">
  <a href="#packages"><b>Packages</b></a> · <a href="#how-it-fits-together"><b>How it fits together</b></a> · <a href="benchmarks"><b>Benchmarks</b></a> · <a href="CONTRIBUTING.md"><b>Contributing</b></a>
</p>

brown_fox parses pages, runs their styles and scripts, lays them out and draws them with Flutter, and it is checked against Chrome. The packages below let you use the same parts in your app.

Used in production by [Lumide](https://lumide.dev), a desktop code editor.

<p align="center">
  <img src="doc/overview.webp" alt="HTML and CSS, SVG and Markdown, each with its source beside what brown_fox draws from it" width="760">
</p>

## Packages

| Package | Use it to | Version | Try it |
|---|---|---|---|
| **[fluffy_svg](packages/fluffy_svg)** | Show SVG files and icons in Flutter, drawn as Chrome draws them | [![pub](https://img.shields.io/pub/v/fluffy_svg?logo=dart)](https://pub.dev/packages/fluffy_svg) | [Run in browser](https://dartpad.lumide.dev/?package=fluffy_svg) |
| **[fluffy_html_view](packages/fluffy_html_view)** | Show HTML with real CSS as a Flutter widget | [![pub](https://img.shields.io/pub/v/fluffy_html_view?logo=dart)](https://pub.dev/packages/fluffy_html_view) | [Run in browser](https://dartpad.lumide.dev/?package=fluffy_html_view) |
| **[fluffy_pdf](packages/fluffy_pdf)** | Show PDF files, fill in their forms and draw on them, without a native library | [![pub](https://img.shields.io/pub/v/fluffy_pdf?logo=dart)](https://pub.dev/packages/fluffy_pdf) | |
| **[fluffy_markdown](packages/fluffy_markdown)** | Parse GitHub Flavored Markdown, and keep up while it streams in. Pure Dart | [![pub](https://img.shields.io/pub/v/fluffy_markdown?logo=dart)](https://pub.dev/packages/fluffy_markdown) | [Run in browser](https://dartpad.lumide.dev/?package=fluffy_markdown) |

Each README has its own setup, examples and benchmarks. The [benchmarks](benchmarks) compare them with other packages on speed, memory and accuracy, including where we're slower, and you can ask for a package to be added.

### The engine

The packages above are built on the first four, except fluffy_pdf, which stands alone. APIs here may change between minor versions.

| Package | What it does |
|---|---|
| [fluffy_core](packages/fluffy_core) | The document arena, names, source text and dirty flags |
| [fluffy_css](packages/fluffy_css) | The CSS parser, selectors and the cascade |
| [fluffy_html](packages/fluffy_html) | The HTML parser |
| [fluffy_render](packages/fluffy_render) | Layout, painting, selection and the document view |
| [fluffy_js](packages/fluffy_js) | The JavaScript engine and the DOM. None of the packages above need it |
| [fluffy_net](packages/fluffy_net), [fluffy_storage](packages/fluffy_storage), [fluffy_workers](packages/fluffy_workers), [fluffy_page_extras](packages/fluffy_page_extras) | Optional web APIs for pages with scripts |
| [lumide_html_preview](packages/lumide_html_preview), [lumide_html_preview_turbo](packages/lumide_html_preview_turbo) | Lumide's live HTML preview |

## How it fits together

```
fluffy_core
├── fluffy_css
│   └── fluffy_svg
└── fluffy_html
    ├── fluffy_markdown
    └── fluffy_render        also uses fluffy_css and fluffy_svg
        └── fluffy_html_view
```

A document is kept in typed arrays, not as an object per element: a node is a number, and its text is a range in the source. That keeps large pages cheap to parse, and lets an edit touch only what changed.

## Contributing

Bug reports and ideas are welcome in the [issues](https://github.com/SoFluffyOS/brown_fox/issues). To change the code, start with [CONTRIBUTING.md](CONTRIBUTING.md). For a security problem, see [SECURITY.md](SECURITY.md).

## Sponsor

If these packages save you time, consider [sponsoring their development](https://github.com/sponsors/simonpham).

## License

[MIT](LICENSE). Some packages include small pieces under other permissive licenses, noted in their own `LICENSE` files. Test files by other people are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

Happy Coding 🦊
