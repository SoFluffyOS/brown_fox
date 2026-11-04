# fluffy_svg

SVG for Flutter, drawn as Chrome draws it. The same code draws the `<svg>`
elements, `<img src="x.svg">` and CSS backgrounds of brown_fox pages; this
package also shows standalone pictures in any Flutter app, with no WebView and
nothing from `material`.

## Showing a picture

```dart
FluffySvg.asset('icons/dart.svg', width: 16, height: 16)
FluffySvg.file('/path/to/logo.svg', fit: BoxFit.contain)
FluffySvg.network('https://img.shields.io/badge/license-MIT-blue')
FluffySvg.network('data:image/svg+xml;base64,PHN2ZyB4bWxucz0i...')
FluffySvg.memory(bytes)
FluffySvg.string('<svg viewBox="0 0 24 24">...</svg>')
FluffySvg(SvgAssetLoader('a.svg', package: 'icons'))
```

Every constructor takes:

| Argument | Meaning |
|---|---|
| `width`, `height` | The box. Without them the picture's own `width`/`height` (or its `viewBox`) sizes it, its aspect ratio kept, as an `<img>` |
| `fit`, `alignment` | How the picture fills the box (`BoxFit.contain` by default) |
| `colorFilter` | Applied to the whole picture: `ColorFilter.mode(color, BlendMode.srcIn)` tints an icon |
| `currentColor` | The color `currentColor` in the document reads |
| `semanticsLabel`, `excludeFromSemantics` | Accessibility |
| `placeholderBuilder`, `errorBuilder` | Shown while loading, and when loading fails or the text holds no `<svg>` |
| `matchTextDirection` | Mirror the picture in right-to-left text |
| `fonts` | Where text gets its fonts (see below) |

Text and bytes (`string`, `memory`, `data:` URLs) are drawn in the first
frame; assets, files and URLs load once and are kept, so a picture shown again
is drawn at once.

The mapping from `flutter_svg` is one to one: `SvgPicture.asset` is
`FluffySvg.asset`, `SvgPicture.file(File(p))` is `FluffySvg.file(p)`,
`SvgPicture.network`, `.memory` and `.string` keep their names, and
`placeholderBuilder`, `errorBuilder`, `colorFilter`, `fit` and `alignment`
keep their meaning.

## Caches

Parsed documents live in `SvgCache.shared` (by text, bounded by count and
characters) and the pictures recorded from them in `SvgPictureCache.shared`
(by document and size, at most 512, disposed when dropped), so an icon in a
list is parsed once and replayed at every size it is shown at.
`FluffySvg.clearCaches()` empties both.

## Fonts

`<text>` is set in the fonts its `font-family` names, by those names, through
the platform's text engine (`SvgFonts.platform`). A host that picks fonts as
Chrome does, as brown_fox's page renderer does from fontconfig, sets
`FluffySvg.defaultFonts` (or passes `fonts:`), with `FontResolver.svg` from
`fluffy_render`.

## Drawing without a widget

```dart
final image = SvgImage.parse(source); // null when there is no <svg>
image?.paint(canvas, Offset.zero & const Size(64, 64));
```

`image.width` and `image.height` are its natural size.

## What it draws

Shapes and paths, transforms, `viewBox` and `preserveAspectRatio`, nested
`<svg>`, `use` and `symbol`, styles from `<style>`, `style` and presentation
attributes through the CSS cascade, opacity, clip paths, masks, linear and
radial gradients, patterns, markers, dashes, text with `tspan`, `textLength`
and `lengthAdjust`, filters (blur, offset, flood, composite, merge, color
matrix, blend, drop shadow), `<image>` with `data:` URLs, `<switch>` and `<a>`.
A standalone file is read as XML: its prolog, DOCTYPE entities, CDATA and
namespace prefixes are understood.

## Accuracy

`tool/svg_compare.sh` draws the resvg test suite, a set of real badges and
Lumide's icons with fluffy_svg, flutter_svg and jovial_svg, and reports the
share of pixels each differs from headless Chrome by, per feature area.
