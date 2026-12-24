## 0.1.1

- Text in the `monospace` family is drawn in a monospace font on macOS, iOS
  and Windows. It was drawn in the default font.

## 0.1.0

First release. Parses standalone SVG files and the `<svg>` of a page, styles
them with the CSS cascade of `fluffy_css` and draws them as Chrome does.
Not drawn yet: SMIL animation. Accuracy against headless Chrome is in
`BENCHMARKS.md`.

- `FluffySvg` widget with `asset`, `file`, `network`, `memory` and `string`
  constructors, or any `SvgLoader`; `width`, `height`, `fit`, `alignment`,
  `matchTextDirection`, `colorFilter`, `currentColor`, `semanticsLabel`,
  `excludeFromSemantics`, `placeholderBuilder`, `errorBuilder`, `fonts`,
  `rasterize` and `externalImages`.
- `DefaultSvgSettings` and `SvgSettings` give a subtree its fonts, the color
  `currentColor` reads and the size from which pictures are parsed on
  another isolate.
- `precacheSvg` loads and parses a picture ahead of time.
- `SvgImage` parses a picture and draws it on any canvas.
- `<text>` is set in the families of its `font-family` list the platform
  has, a generic family as the family it stands for (fontconfig's on
  Linux), as Chrome resolves the list.
- A raster cache for icons and fragment shaders for the pixel-by-pixel
  filters.
- `package:fluffy_svg/engine.dart` holds the renderer's internals for
  embedding it in an HTML engine; it is not covered by semantic versioning.
