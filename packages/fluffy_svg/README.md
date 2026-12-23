# fluffy_svg

SVG for Flutter, drawn as Chrome draws it: the CSS cascade, filters, text,
masks, gradients and patterns, with no WebView and nothing from `material`.
The same code draws the `<svg>` elements, `<img src="x.svg">` and CSS
backgrounds of the pages of brown_fox, a pure-Dart HTML, CSS and JavaScript
engine; this package shows standalone pictures in any Flutter app.

Accuracy against headless Chrome, as the share of pixels that differ, over
the resvg test suite (1,762 cases), real badges, icons, illustrations and
files exported by icon sets, drawing programs, chart libraries and diagram
tools:

| | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| Mean share of differing pixels | 0.17% | 20.11% | 16.28% |
| Cases under 1% (of 1,957) | 1,884 | 768 | 802 |

The method, the per-area results and what drawing costs with each renderer
are in [BENCHMARKS.md](BENCHMARKS.md). The comparison tools themselves live
in the source repository, not in this package.

In a release app it adds about 1.3 MB of Dart code and 88 KB of shaders,
between two and three times what flutter_svg adds
([Size](BENCHMARKS.md#size)).

In profile and release Linux builds on a GPU it makes an icon's picture in
about 26 microseconds of main-thread time (flutter_svg 46, jovial_svg 79;
flutter_svg's picture arrives 1.2 ms later, parsed on another isolate), an
illustration in 215 (flutter_svg 261) and a badge in 89, level with
flutter_svg (95; in a release build 88 against flutter_svg's 83).
flutter_svg takes less main thread for the first load of a badge or
illustration in a process (155 microseconds against 461 for a badge, most
of the difference laying out strings the process has not set before), and
the first picture of a process costs fluffy_svg about 0.45 ms against
flutter_svg's 0.14, or 0.22 ms after `FluffySvg.warmUp()` (itself 0.9 ms,
spent when the app chooses). Files of 32K characters or more are parsed
on its own parse isolate, so a scrolled page of icons, badges and large
flags keeps its p99 UI time at 0.27 ms (flutter_svg 0.28), and its raster
cache takes a sixth of that page's raster time
([Release build timings](BENCHMARKS.md#release-build-timings)).

## Install

```yaml
dependencies:
  fluffy_svg: ^0.1.0
```

Flutter 3.38 or later. The package uses fragment shaders for the filters that
work pixel by pixel (they ship with the package and load on first use).

## Minimal use

```dart
import 'package:fluffy_svg/fluffy_svg.dart';

FluffySvg.string(
  '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>',
  width: 24,
  height: 24,
)
```

`example/` is a small app showing a picture from a string, an asset and
bytes.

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
| `rasterize` | Draw a bitmap rasterized once per size, as glyphs are (default), or vectors each frame |
| `externalImages` | Load `<image>` pictures named by URLs other than `data:` (see below) |

Text and bytes (`string`, `memory`, `data:` URLs) are drawn in the first
frame; assets, files and URLs load once and are kept, so a picture shown again
is drawn at once, and a hundred widgets showing the same asset load it once.
A hot reload reads assets and files again. A file of 32K characters or more
(a detailed flag, a map) is parsed and styled on another isolate, so its
parse holds up no frame, and is shown once ready, as an asset is; only
drawing it into a picture stays on the main thread. In a browser, URLs are
fetched with the browser's `fetch` and files cannot be read.

A picture that fails to load, or whose text holds no `<svg>`, shows
`errorBuilder`'s widget; without one it is reported to
`FlutterError.onError`, as `Image` reports a bitmap it cannot load.

### Defaults for a subtree

`DefaultSvgSettings` gives the widgets below it the fonts, the color
`currentColor` reads (for a dark theme, say) and the size from which
pictures are parsed on another isolate. A widget's own `fonts` and
`currentColor` win over them.

```dart
DefaultSvgSettings(
  settings: SvgSettings(
    currentColor: switch (isDark) {
      true => const Color(0xFFE0E0E0),
      false => const Color(0xFF202020),
    },
    backgroundParseThreshold: 32 * 1024, // null parses everything in place
  ),
  child: app,
)
```

### Precaching

`precacheSvg` loads and parses a picture ahead of time, as `precacheImage`
readies a bitmap, so the widget that shows it later draws it in its first
frame:

```dart
await precacheSvg(const SvgAssetLoader('icons/dart.svg'), context);
```

The first picture of a process also pays for the parser's, the cascade's
and the renderer's code meeting their first document: an icon that later
costs 0.03 ms of the main thread costs 0.45 ms as the first (Linux, AOT).
`FluffySvg.warmUp()` draws a small built-in picture, about 0.9 ms once, to
pay most of that at a moment of your choosing, such as before `runApp`;
the first icon then costs 0.22 ms:

```dart
void main() {
  FluffySvg.warmUp();
  runApp(const App());
}
```

### Loading from elsewhere

`FluffySvg.network` uses `dart:io`'s `HttpClient` (the browser's `fetch` on
the web) and needs no other package. For your own client, a cache on disk
or authentication, extend `SvgLoader`:

```dart
final class MyLoader extends SvgLoader {
  const MyLoader(this.url);

  final String url;

  @override
  Object get cacheKey => ('my', url);

  @override
  Future<String> load(AssetBundle bundle) async =>
      decodeSvgBytes(await myClient.get(url)); // UTF-8, UTF-16 or gzip

  @override
  String toString() => 'MyLoader($url)';
}

FluffySvg(MyLoader('https://example.com/logo.svg'))
```

The mapping from `flutter_svg` is one to one: `SvgPicture.asset` is
`FluffySvg.asset`, `SvgPicture.file(File(p))` is `FluffySvg.file(p)`,
`SvgPicture.network`, `.memory` and `.string` keep their names, and
`placeholderBuilder`, `errorBuilder`, `colorFilter`, `fit`, `alignment`,
`matchTextDirection`, `semanticsLabel` and `excludeFromSemantics` keep
their meaning. `theme: SvgTheme(currentColor: c)` is `currentColor: c`,
or `DefaultSvgSettings` for a subtree, and `svg.cache` is
`FluffySvg.clearCaches()`. The loader classes share flutter_svg's names, so
a file that imports both packages hides one set.

## Embedded pictures

`<image>` shows PNG, JPEG, GIF (its first frame), WebP
and SVG pictures, `data:` URLs in base64 or percent-encoded; a bitmap
without a media type is sniffed, an SVG picture needs `image/svg+xml`, as
Chrome takes them, and a gzipped SVG is read when it is fetched, not from a
`data:` URL, where Chrome shows none. By default
a picture follows Chrome's rules for an SVG shown by `<img>` or as a CSS
background: it reads `data:` URLs and fetches nothing else, showing
Chrome's broken-image icon for a web URL and nothing for a relative one.
`externalImages: true` loads other URLs as Chrome does for an SVG inline in
a page, resolved against where the document came from: a file's folder
for `FluffySvg.file`, the asset's folder for `FluffySvg.asset`, the URL
for `FluffySvg.network` (whose `headers` go with each request); absolute
`http`, `https` and `file` URLs work from any loader. A host with its own
way of finding files passes an `SvgFetcher` to `SvgImage.loadImages`.
An SVG shown by another's `<image>` reads only `data:` URLs either way,
as in Chrome, so documents cannot load each other in a loop, and nesting
stops after four levels. Pictures arrive after the first frame; the
widget draws again as they do.

## Caches

The names in this section are in `package:fluffy_svg/engine.dart`, the
renderer's internals for embedding it, which may change in any release;
an app needs only `FluffySvg.clearCaches()`.

Parsed documents live in `SvgCache.shared` (by text, bounded by count and
characters). A document that does not depend on the size it is drawn at
(one with a `viewBox` or a size of its own, and no pattern, SVG picture
or filter other than a blur) is recorded once, as flutter_svg compiles a
picture, and drawn at any size by replaying that recording. It is
recorded right after the parse returns (in a microtask, so a picture
loaded is ready by the frame that shows it), by its first draw when that
comes sooner, or, when it shows bitmaps, once they are made. Copies a
`<use>` shows that are alike are recorded once and replayed. A blur,
offset or not, as badges shadow their text with, is drawn as a layer
whose blur Skia applies at the resolution the recording is replayed at;
the widget draws such a picture from the raster cache's bitmap even with
`rasterize: false`, so its blur is worked out once. An icon is then drawn as a font's glyph is: `SvgRasterCache`
rasterizes it once per size and device pixel ratio (on the raster thread)
and each frame draws that bitmap on whole device pixels. The color filter,
and the tint of a picture painted only in `currentColor`, are applied as the
bitmap is drawn, so hover and theme colors never rasterize again. The cache
is bounded by bytes (32 MB), empties itself under memory pressure, and
pictures larger than 512 by 512 device pixels, or drawn rotated, are drawn
as vectors from `SvgPictureCache.shared` (by document and size, at most 512
pictures). A larger picture with much to draw, such as a flag with a coat of
arms, gets a bitmap too, up to 2 million pixels, once its size has held for
a frame; while it is zoomed it stays vectors. On Impeller, whose antialiasing
leaves thin lines uneven, bitmaps of up to 256 by 256 pixels are drawn at
twice their size and scaled down. `FluffySvg.clearCaches()` empties them, and the text loaded.

Text set in fonts that do not change (`SvgFonts.platform`) is shaped once
for every picture that sets the same string in the same style, and the
paragraph it is drawn with is kept (`SvgShapeCache`, 512 shapes and 128
paragraphs, least recently used first out), and a `<text>` holding
characters alone is laid out once for every picture that sets the same
characters at the same positions in the same style (256 layouts);
`SvgTextLayout.forgetShapes()` empties both when fonts change. Pictures
share the styles their elements are given: one whose elements all stand
where elements of a picture styled before stood (the same names, the same
attributes that can reach a style, and the same of their ancestors, under
the same sheet; a sheet of the picture's own counts when its selectors
read only names, ids, classes, ancestors and states) takes
their styles without a style engine, and so do the copies its `<use>`
elements show (`SvgStyleMemo`). A hundred icons styled alike are styled
by the cascade once.

A frame of a list of 200 file icons costs 2.2 ms from the raster cache, 5.4 ms
as vectors, 5.3 ms with flutter_svg and 1.5 ms as font glyphs
(flutter_tester, CPU raster); see [BENCHMARKS.md](BENCHMARKS.md).

## Fonts

`<text>` is set in the fonts its `font-family` names, by those names, through
the platform's text engine (`SvgFonts.platform`), resolved as Chrome
resolves a list: Latin text in the first family of the list the system has,
other characters in every family of it the system has, a generic family as
the family it stands for (on Linux, fontconfig's answer). A list such as
`Verdana, Geneva, DejaVu Sans, sans-serif` costs Flutter's text engine
about 50 ms for each new weight when it is given whole on Linux; resolved,
the first text in it costs a few milliseconds once.
`PlatformSvgFonts(sansSerif: 'Roboto')`, given to `fonts:` or to
`SvgSettings.fonts`, maps the generic families to fonts of your choice. An
engine that picks fonts itself, as brown_fox's page renderer does from
fontconfig, extends `SvgFonts` with the types of
`package:fluffy_svg/engine.dart`, which semantic versioning does not cover.

## Drawing without a widget

```dart
final image = SvgImage.parse(source, currentColor: color); // null without <svg>
image?.paint(canvas, Offset.zero & const Size(64, 64));
```

`image.width` and `image.height` are its natural size.
`await SvgImage.parseInBackground(source)` parses on another isolate (one
kept for the process while it has work) and returns the same picture;
it is worth it for large files, as an isolate's round trip costs about
as much main-thread time as parsing a few kilobytes in place.

## What it draws

Shapes and paths (a rect's `width` and `height` from CSS too, as SVG 2
has them), `paint-order`, transforms, `viewBox` and `preserveAspectRatio`, nested
`<svg>`, `use` and `symbol`, styles from `<style>`, `style` and presentation
attributes through the CSS cascade, opacity, clip paths (and the CSS
basic shapes `circle()`, `ellipse()`, `inset()` and `polygon()`), masks,
linear and
radial gradients, patterns, markers, dashes, text with `tspan` (its own
opacity, clip path, mask and filter too), shaped a line at a time as
Chrome shapes it (right to left and bidirectional, joined scripts keeping
their forms under per-character positions, emoji in the color emoji font),
`textLength`
and `lengthAdjust` (on elements inside one another too, as Chrome spreads
them), `<textPath>` (vertical text too, and text after one going on from
the end of its path), `baseline-shift`, small capitals,
`text-decoration` filled and stroked as the glyphs are, vertical writing modes
(Latin turned on its side, East Asian scripts upright), filters (blur, offset, flood, composite, merge, color
matrix, component transfer, blend, drop shadow, tile, image (a picture or
an element, an element imaged by its own filter filtered as deep as Chrome
filters it), turbulence, diffuse and specular lighting with distant, point
and spot lights, morphology, convolution and displacement, and the CSS
filter functions, alone or listed with filters by URL), `<image>` (see above; a picture that cannot be had shows
Chrome's broken-image icon), `image-rendering`, `shape-rendering` (hard
edges for `crispEdges`), `text-rendering` (unhinted glyphs for
`geometricPrecision`, as shields.io badges ask), `<switch>` and
conditional attributes (a standalone picture, which cannot lay out HTML,
passes over a `<foreignObject>` for the fallback after it, as draw.io
exports its labels), and `<a>`. The primitives that work pixel by pixel run in
fragment shaders (`shaders/`) ported from the Skia code Chrome draws them
with; they load once per process, and a picture drawn before they arrive is
drawn again when they do. Not drawn yet: SMIL animation.
A standalone file is read as XML: its prolog, DOCTYPE entities, CDATA and
namespace prefixes are understood, in UTF-8 or UTF-16.

Malformed or hostile input does not throw: what parses is drawn (where
Chrome would show nothing), elements nest up to 5000 deep, as Chrome's
parser reads them, entities that expand into each other stop growing at 4
million characters, references loop at most 24 deep, and one paint draws
at most 500,000 elements, so a `<use>` of a `<use>` of ... that stands for
millions of shapes draws in a fraction of a second.

## Accuracy

`tool/svg_compare.sh` in the source repository draws the resvg test suite, a
set of real badges, Lumide's icons, illustrations and files exported by icon
sets, drawing programs, chart libraries and diagram tools with fluffy_svg,
flutter_svg and jovial_svg, and reports the share of pixels each differs from headless
Chrome by, per feature area. [BENCHMARKS.md](BENCHMARKS.md) gives the latest
results, and what drawing costs with each renderer. What differs most is
text, whose glyphs Chrome draws with subpixel (LCD) antialiasing.
