<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_svg/doc/screenshots/banner.webp" alt="fluffy_svg: SVG for Flutter, drawn as Chrome draws it" width="100%">
</p>

<h1 align="center">fluffy_svg</h1>

<p align="center">
  <b>SVG for Flutter, drawn as Chrome draws it. Filters, text, masks and CSS included.</b>
</p>

<p align="center">
  <a href="https://pub.dev/packages/fluffy_svg"><img src="https://img.shields.io/pub/v/fluffy_svg?logo=dart" alt="pub package"></a>
  <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_svg/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/Flutter-3.38%2B-02569B?logo=flutter" alt="Flutter 3.38 or later">
  <a href="https://github.com/sponsors/simonpham"><img src="https://img.shields.io/badge/sponsor-SoFluffy-db61a2" alt="Sponsor"></a>
</p>

<p align="center">
  <a href="#getting-started"><b>Getting started</b></a> · <a href="#benchmarks"><b>Benchmarks</b></a> · <a href="#coming-from-flutter_svg"><b>Coming from flutter_svg</b></a> · <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_svg/doc/guide.md"><b>Guide</b></a>
</p>

<p align="center">
  <a href="https://dartpad.lumide.dev/?package=fluffy_svg"><img src="https://dartpad.lumide.dev/assets/badges/run-on-lumide-dartpad.svg" alt="Run on Lumide DartPad" width="340" height="72"></a>
</p>

Icons are easy. Then a designer sends a file with a drop shadow, a badge sets text in a font, a logo has a `<style>` sheet, and half of it is missing on screen.

**fluffy_svg** draws the whole file. It runs the CSS cascade, lays out text and draws every filter, and it is checked against Chrome on 1,957 files.

- **Accurate.** 0.17% of pixels differ from Chrome on average, over the resvg test suite and real icons, badges and exports.
- **Fast to scroll.** A picture is drawn once into a bitmap and reused, as a font does with its glyphs. Tints and hover colors never draw it again.
- **Easy to switch to.** The constructors match flutter_svg's, so most code only changes a name.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_svg/doc/screenshots/compare-dark.webp">
    <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_svg/doc/screenshots/compare.webp" alt="Four SVG files in three columns. fluffy_svg matches Chrome; flutter_svg misses the text on a path, the lighting filter and the mask" width="640">
  </picture>
</p>

## Getting started

```sh
flutter pub add fluffy_svg
```

```dart
import 'package:fluffy_svg/fluffy_svg.dart';

FluffySvg.asset('icons/fox.svg', width: 24, height: 24)
```

## What you get

### Any source

```dart
FluffySvg.asset('icons/fox.svg')
FluffySvg.network('https://example.com/logo.svg')
FluffySvg.file('/path/to/logo.svg')
FluffySvg.memory(bytes)
FluffySvg.string('<svg viewBox="0 0 24 24">...</svg>')
```

Strings and bytes show in the first frame. Assets, files and URLs load once and are kept. For your own client or cache, extend `SvgLoader`.

### The whole of SVG

- **Styles:** `<style>` sheets, selectors, `calc()` and custom properties.
- **Text:** fonts, `tspan`, text on a path, right-to-left and vertical text.
- **Filters:** blur, shadows, lighting, turbulence, displacement, color matrices and the rest.
- **Painting:** gradients, patterns, masks, clip paths, markers, dashes and blend modes.
- **Structure:** `<use>`, `<symbol>`, nested `<svg>`, `<switch>` and embedded images.

Not drawn yet: animation.

### Colors and themes

```dart
// Tint a whole icon.
FluffySvg.asset('icons/fox.svg', colorFilter: ColorFilter.mode(color, BlendMode.srcIn))

// Set what `currentColor` means for every picture below.
DefaultSvgSettings(
  settings: SvgSettings(currentColor: color),
  child: app,
)
```

### Safe with any file

Broken or hostile files don't throw or hang: nesting, entities and `<use>` loops are all bounded. Large files are parsed on another isolate, so they don't hold up a frame.

## Options

| Option | What it does |
|---|---|
| `width`, `height` | The size. Without them, the picture's own |
| `fit`, `alignment` | How the picture fills its box |
| `colorFilter` | Tints the whole picture |
| `currentColor` | The color `currentColor` stands for |
| `semanticsLabel`, `excludeFromSemantics` | Accessibility |
| `placeholderBuilder`, `errorBuilder` | What shows while loading, and when it fails |
| `matchTextDirection` | Mirrors the picture in right-to-left text |
| `fonts` | Where text gets its fonts |
| `rasterize` | Draw through a bitmap (the default), or as vectors every frame |
| `externalImages` | Load the pictures an SVG links to |

`precacheSvg` loads a picture ahead of time, and `FluffySvg.clearCaches()` empties the caches. The [guide](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_svg/doc/guide.md) covers the rest.

## Benchmarks

### Accuracy

The share of pixels that differ from headless Chrome, over 1,957 files: the [resvg](https://github.com/linebender/resvg) test suite, badges, icons, illustrations and files exported by drawing and chart tools.

| | fluffy_svg | flutter_svg 2.5.1 | jovial_svg 1.1.31 |
|---|---:|---:|---:|
| Average difference | **0.17%** | 20.11% | 16.28% |
| Files under 1% | **1,884** | 768 | 802 |

These come from Flutter's software renderer, which smooths edges as Chrome does. On a GPU, edges differ a little: 0.06% to 0.19% on icons.

### Speed

The time from an SVG's text to a picture ready to draw, for a file seen before. Less is better.

| | fluffy_svg | flutter_svg |
|---|---:|---:|
| Icon | **0.02 ms** | 0.20 ms |
| Badge with text | **0.08 ms** | 0.38 ms |
| Illustration | **0.17 ms** | 1.14 ms |
| Exported file | **0.10 ms** | 0.41 ms |

flutter_svg parses on another isolate, so part of its time is waiting. On the main thread alone, an icon costs 0.02 ms against 0.04, an illustration about the same with both, and an exported file 0.10 ms against 0.06.

Medians of three runs on 23 December 2026: a release build on an Apple M2 Pro, macOS 26.6, Flutter 3.50.4.

fluffy_svg is not the best choice everywhere. It adds about 1.4 MB to an Android app, against 0.5 MB for flutter_svg, and it takes longer on the main thread the first time it sets new text. If your app only shows simple icons and size matters most, flutter_svg is a good fit.

[BENCHMARKS.md](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_svg/BENCHMARKS.md) has every table and how to run them.

## Coming from flutter_svg

| flutter_svg | fluffy_svg |
|---|---|
| `SvgPicture.asset(name)` | `FluffySvg.asset(name)` |
| `SvgPicture.network(url)` | `FluffySvg.network(url)` |
| `SvgPicture.file(File(path))` | `FluffySvg.file(path)` |
| `SvgPicture.string`, `.memory` | `FluffySvg.string`, `.memory` |
| `theme: SvgTheme(currentColor: c)` | `currentColor: c` |
| `svg.cache.clear()` | `FluffySvg.clearCaches()` |

The other arguments keep their names.

## Platforms

Written for Android, iOS, Linux, macOS, web and Windows. On the web, files on disk can't be read and URLs follow the browser's CORS rules.

## Contributing

Bug reports and ideas are welcome on [GitHub](https://github.com/SoFluffyOS/brown_fox/issues). A small file that shows the problem helps the most.

## Sponsor

If fluffy_svg saves you time, consider [sponsoring its development](https://github.com/sponsors/simonpham).

## License

MIT. See [LICENSE](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_svg/LICENSE). The filter shaders are ported from Skia (BSD-3-Clause); the same file has the notices.

Happy Coding 🦊
