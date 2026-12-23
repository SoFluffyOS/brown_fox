<h1 align="center">brown_fox</h1>

<p align="center">
  <b>HTML, CSS, SVG and Markdown for Dart and Flutter, without a WebView.</b>
</p>

<p align="center">
  <a href="#packages"><b>Packages</b></a> · <a href="#how-it-fits-together"><b>How it fits together</b></a> · <a href="CONTRIBUTING.md"><b>Contributing</b></a> · <a href="https://github.com/sponsors/simonpham"><b>Sponsor</b></a>
</p>

A web engine written in Dart. It parses pages, runs the CSS cascade, lays them out and draws them with Flutter, and it is checked against Chrome. [Lumide](https://lumide.dev) uses it for its previews; the packages below let you use the same parts in your app.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="packages/fluffy_html_view/doc/screenshots/article-dark.webp">
    <img src="packages/fluffy_html_view/doc/screenshots/article.webp" alt="An article with a heading, a CSS grid of cards, a table and tags, drawn by fluffy_html_view" width="620">
  </picture>
</p>

## Packages

| Package | Use it to |
|---|---|
| [**fluffy_svg**](packages/fluffy_svg) | Show SVG files and icons in Flutter, drawn as Chrome draws them |
| [**fluffy_html_view**](packages/fluffy_html_view) | Show HTML with real CSS as a Flutter widget |
| [**fluffy_markdown**](packages/fluffy_markdown) | Parse GitHub Flavored Markdown, and keep up while it streams in. Pure Dart |

Each README has its own setup, examples and benchmarks.

### Building blocks

The packages above are made of these. They are published because the others need them, and their APIs may change between minor versions.

| Package | What it does |
|---|---|
| [fluffy_core](packages/fluffy_core) | The document arena, names, source text and dirty flags |
| [fluffy_css](packages/fluffy_css) | The CSS parser, selectors and the cascade |
| [fluffy_html](packages/fluffy_html) | The HTML parser |
| [fluffy_render](packages/fluffy_render) | Layout, painting, selection and the document view |

### Not published

| Package | What it does |
|---|---|
| [fluffy_js](packages/fluffy_js) | The JavaScript engine and the DOM |
| [fluffy_net](packages/fluffy_net), [fluffy_storage](packages/fluffy_storage), [fluffy_workers](packages/fluffy_workers), [fluffy_page_extras](packages/fluffy_page_extras) | Optional web APIs for pages with scripts |
| [lumide_html_preview](packages/lumide_html_preview), [lumide_html_preview_turbo](packages/lumide_html_preview_turbo) | Lumide's live HTML preview |

None of the published packages contain or need the JavaScript engine.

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

## License

Each package on pub.dev is MIT licensed, with a `LICENSE` file in its folder. Some include small pieces under other permissive licenses, noted in the same file. The unpublished ones have no license yet. Test files by other people are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

Happy Coding 🦊
