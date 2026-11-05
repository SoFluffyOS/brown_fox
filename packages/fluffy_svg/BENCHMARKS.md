# fluffy_svg benchmarks

How closely fluffy_svg draws SVG as Chrome does, and what drawing costs,
measured against two other Flutter SVG renderers on the same files at the
same sizes. Every number below comes from one run on commit `72038fb7`
(5 November 2026); the raw results are in [`benchmarks/`](benchmarks/).

## What was compared

| | Version |
|---|---|
| fluffy_svg | this repository, commit `72038fb7` |
| flutter_svg | 2.3.2 |
| jovial_svg | 1.1.31 |
| Headless Chrome (the reference) | 155.0.8059.84 |

Machine: AMD Ryzen 9 7945HX (32 threads), 30 GB, Ubuntu 26.04.1 LTS, kernel
7.0.0-38. Flutter 3.47.7 (stable), Dart 3.13.5. All drawing runs in
`flutter_tester`, which rasterizes on the CPU and
runs Dart in JIT (debug) mode. The figures compare the renderers with one
another; they are not what a release build on a GPU would show. A release
Linux desktop build with the GPU backend was not measured: it needs a
display, and this machine runs the benchmarks without one.

## Accuracy

### Corpus

| Area | Cases | Source | Licence |
|---|---:|---|---|
| resvg | 1762 | The test suite of [resvg](https://github.com/linebender/resvg) (`crates/resvg/tests/tests`), checked out outside this repository | Apache-2.0 or MIT |
| badges | 14 | Real badges from shields.io, badgen.net and GitHub Actions, fetched once; URLs in [`tool/corpus/badges/SOURCES.txt`](tool/corpus/badges/SOURCES.txt) | as served by those sites |
| icons | 101 | Lumide's icons and the Material file and folder icons of its `lumide_material_icons` plugin ([`tool/corpus/lumide_icons/SOURCES.txt`](tool/corpus/lumide_icons/SOURCES.txt)) | Lumide's; Material icons Apache-2.0 |
| illustrations | 8 | Public-domain flags from Wikimedia Commons and three Twemoji pictures ([`tool/corpus/illustrations/SOURCES.txt`](tool/corpus/illustrations/SOURCES.txt)) | public domain; Twemoji CC BY 4.0 |
| images | 37 | Pictures embedded by `<image>` and `<feImage>`, made by [`tool/make_image_cases.py`](tool/make_image_cases.py) | this repository |
| images-document | 6 | Files beside the document that its `<image>` elements name, made by the same script | this repository |

### Method

Each case is drawn at the same size by Chrome and by each renderer: the
width and height of its `<svg>` (or its `viewBox`, or 200 by 200), times 2
for badges and images and times 4 for icons, at most 800 pixels a side.
Chrome draws the file through an `<img>` on a white page at device scale
1, except the images-document cases, which Chrome opens as a document so it
loads the files they name (fluffy_svg is then given a fetcher that reads
the files beside the document; an SVG shown by `<img>` loads only `data:`
URLs, as Chrome does). A pixel differs when the grey value of its
difference from Chrome's is over 48 of 255; a case's score is the share of
its pixels that differ. The tables give the mean share per area and, in
brackets, how many cases are under 1%. Text is set in the fonts Chrome
picks on this machine (fontconfig); flutter_svg and jovial_svg are given the
same font files by family name.

### Per area

| Area | Cases | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|---:|
| badges | 14 | 1.43% (4) | 84.21% (0) | 46.22% (0) |
| icons | 101 | 0.00% (101) | 0.45% (100) | 0.00% (101) |
| illustrations | 8 | 0.00% (8) | 0.35% (7) | 12.50% (7) |
| images | 37 | 0.01% (37) | 28.89% (2) | 21.41% (3) |
| images-document | 6 | 0.00% (6) | 50.22% (0) | 50.22% (0) |
| resvg/filters | 413 | 0.28% (398) | 27.29% (111) | 27.40% (122) |
| resvg/masking | 94 | 0.07% (93) | 20.36% (41) | 12.93% (59) |
| resvg/paint-servers | 158 | 0.07% (157) | 22.42% (83) | 16.63% (92) |
| resvg/painting | 310 | 0.22% (290) | 12.25% (162) | 12.43% (146) |
| resvg/shapes | 133 | 1.00% (122) | 23.19% (88) | 6.12% (109) |
| resvg/structure | 267 | 1.46% (254) | 22.13% (107) | 17.84% (131) |
| resvg/text | 387 | 1.71% (228) | 19.96% (11) | 14.05% (4) |
| **all** | 1928 | 0.73% (1698) | 20.66% (712) | 16.53% (774) |

The images area counts the `images` cases alone here; the report's own
`images` line adds the six of images-document.

What fluffy_svg still draws unlike Chrome is mostly text, where glyph
edges differ from Chrome's by a pixel here and there and decorations are
drawn by the text engine, a filter function list (`drop-shadow()` with
`em` lengths) and shapes and structure cases where a stroke's edge lands a
pixel apart.

### Filters per primitive

`feTurbulence`, the lighting primitives and lights, `feMorphology`,
`feConvolveMatrix`, `feDisplacementMap`, the tables of
`feComponentTransfer` and `feComposite`'s arithmetic are drawn by fragment shaders ported from the Skia
code Chrome draws them with.

| Group | Cases | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|---:|
| enable-background | 21 | 0.00% (21) | 2.14% (17) | 1.82% (18) |
| feBlend | 11 | 0.00% (11) | 35.37% (3) | 35.37% (3) |
| feColorMatrix | 16 | 0.04% (16) | 24.72% (7) | 24.72% (7) |
| feComponentTransfer | 22 | 0.00% (22) | 1.28% (21) | 1.28% (21) |
| feComposite | 20 | 0.00% (20) | 47.23% (6) | 47.23% (6) |
| feConvolveMatrix | 25 | 0.06% (24) | 10.56% (0) | 9.52% (11) |
| feDiffuseLighting | 23 | 0.01% (23) | 66.71% (1) | 67.17% (1) |
| feDisplacementMap | 3 | 1.32% (1) | 12.00% (1) | 12.00% (1) |
| feDistantLight | 4 | 0.00% (4) | 84.98% (0) | 84.98% (0) |
| feDropShadow | 8 | 0.00% (8) | 4.46% (1) | 4.41% (1) |
| feFlood | 9 | 0.07% (9) | 61.88% (0) | 64.95% (0) |
| feGaussianBlur | 13 | 0.00% (13) | 7.73% (5) | 7.71% (5) |
| feImage | 28 | 0.45% (25) | 41.14% (0) | 41.30% (0) |
| feMerge | 3 | 0.00% (3) | 6.58% (0) | 6.04% (0) |
| feMorphology | 17 | 0.00% (17) | 5.12% (12) | 5.42% (12) |
| feOffset | 9 | 0.03% (9) | 20.09% (2) | 20.13% (2) |
| fePointLight | 4 | 0.33% (3) | 76.25% (0) | 76.12% (0) |
| feSpecularLighting | 8 | 0.00% (8) | 14.98% (0) | 14.98% (0) |
| feSpotLight | 12 | 0.11% (11) | 87.56% (0) | 87.56% (0) |
| feTile | 7 | 0.63% (6) | 42.31% (0) | 44.51% (0) |
| feTurbulence | 19 | 0.00% (19) | 25.54% (0) | 26.49% (0) |
| filter | 78 | 0.26% (73) | 20.45% (15) | 20.44% (14) |
| filter-functions | 44 | 1.52% (43) | 10.88% (20) | 10.88% (20) |
| flood-color | 7 | 0.00% (7) | 92.16% (0) | 92.16% (0) |
| flood-opacity | 2 | 0.00% (2) | 92.16% (0) | 92.16% (0) |

### Per case

flutter_svg drew every badge blank in this setup (a single colour, the
background), which is where its scores near 90% come from; jovial_svg drew
parts of their shapes and none of their text. Two image cases are pictures
Chrome cannot show and draws as its broken-image icon, which fluffy_svg
draws as well: `svgz` (a gzipped SVG in a `data:` URL) and
`external_missing` (a file that is not there).

#### badges

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| badgen_npm | 0.14% | 41.46% | 41.01% |
| build_passing | 2.00% | 91.26% | 51.63% |
| coverage | 1.84% | 92.20% | 51.15% |
| discord | 1.73% | 92.76% | 49.42% |
| downloads | 1.37% | 91.62% | 51.83% |
| flat_square | 0.98% | 90.95% | 45.95% |
| for_the_badge | 0.88% | 94.02% | 22.91% |
| github_actions | 0.72% | 37.57% | 33.96% |
| license_mit | 1.84% | 91.81% | 52.20% |
| logo_github | 2.40% | 90.08% | 45.52% |
| npm_version | 1.18% | 93.39% | 50.38% |
| plastic | 2.10% | 90.45% | 57.38% |
| pub_version | 1.43% | 92.98% | 48.80% |
| social | 1.36% | 88.44% | 44.91% |

#### illustrations

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| flag_brazil | 0.00% | 0.01% | 100.00% |
| flag_ecuador | 0.00% | 0.00% | 0.00% |
| flag_mexico | 0.00% | 2.60% | 0.00% |
| flag_spain | 0.00% | 0.22% | 0.00% |
| flag_united_states | 0.00% | 0.00% | 0.00% |
| twemoji_ferris_wheel | 0.00% | 0.00% | 0.00% |
| twemoji_globe | 0.00% | 0.00% | 0.00% |
| twemoji_lion | 0.00% | 0.00% | 0.00% |

#### images

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| as_mask | 0.00% | 50.38% | 50.38% |
| clip_path | 0.00% | 26.71% | 2.62% |
| external_blocked_in_img | 0.00% | 0.00% | 0.00% |
| fe_image_element | 0.00% | 36.00% | 36.00% |
| fe_image_picture | 0.00% | 48.00% | 48.00% |
| filter_on_image | 0.00% | 10.35% | 10.35% |
| gif_first_frame | 0.00% | 3.64% | 3.64% |
| in_marker | 0.00% | 9.57% | 9.57% |
| in_pattern | 0.00% | 63.91% | 63.91% |
| jpeg | 0.00% | 2.56% | 2.56% |
| mask_on_image | 0.00% | 38.30% | 1.15% |
| natural_size | 0.00% | 8.12% | 10.44% |
| opacity | 0.00% | 44.41% | 0.14% |
| optimize_speed | 0.00% | 3.64% | 3.64% |
| par_none | 0.00% | 2.29% | 2.29% |
| par_none_svg | 0.00% | 40.00% | 40.00% |
| par_xMaxYMax_meet | 0.00% | 23.18% | 23.18% |
| par_xMaxYMax_meet_svg | 0.00% | 40.00% | 40.00% |
| par_xMidYMid_slice | 0.04% | 4.52% | 4.52% |
| par_xMidYMid_slice_svg | 0.00% | 40.00% | 40.00% |
| par_xMinYMax_slice | 0.04% | 14.29% | 14.29% |
| par_xMinYMax_slice_svg | 0.00% | 40.00% | 40.00% |
| par_xMinYMin_meet | 0.00% | 17.21% | 17.21% |
| par_xMinYMin_meet_svg | 0.00% | 40.00% | 40.00% |
| pixelated | 0.00% | 0.00% | 0.00% |
| png | 0.00% | 3.64% | 3.64% |
| png_no_mime | 0.00% | 100.00% | 3.64% |
| png_xlink | 0.00% | 3.64% | 3.64% |
| svg_base64 | 0.00% | 50.52% | 50.52% |
| svg_embeds_png | 0.00% | 60.98% | 60.98% |
| svg_percent_encoded | 0.00% | 100.00% | 50.52% |
| svg_with_size | 0.00% | 64.00% | 64.00% |
| svgz | 0.41% | 25.59% | 25.59% |
| through_use | 0.00% | 29.57% | 1.90% |
| transformed | 0.00% | 2.10% | 2.10% |
| webp | 0.00% | 3.64% | 3.64% |
| width_only | 0.00% | 18.00% | 18.00% |

#### images-document

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| external_fe_image | 0.00% | 48.00% | 48.00% |
| external_jpeg | 0.00% | 60.72% | 60.72% |
| external_missing | 0.00% | 17.70% | 17.70% |
| external_png | 0.00% | 60.12% | 60.12% |
| external_svg | 0.00% | 50.75% | 50.75% |
| external_svg_loads_nothing_more | 0.00% | 64.00% | 64.00% |

## Performance

All timings are medians of several warmed runs, taken under the
machine-wide bench lock with nothing else running, in a memory-capped
process. Times in the cost tables are microseconds; frame times are
milliseconds.

### Cost per file

`tool/svg_bench.sh costs`. For each file of a set, drawn at its size
(icons 24 by 24, badges at their own size, illustrations fitted in 400 by
400), at device pixel ratio 2, 7 runs, the first dropped; the table gives
the median over the files of each file's median.

- Parse: text to a drawable picture. fluffy_svg parses, styles with the CSS
  cascade and lays out text; flutter_svg's loader parses and compiles to a
  `Picture` (its cache cleared each run); jovial_svg parses into its tree.
- After parse: what runs after the parse returns and before the first
  draw (the bench awaits a microtask, then the pictures the document
  shows). fluffy_svg records a picture that does not depend on the size it
  is drawn at (one with a `viewBox` or a size of its own, and no pattern,
  SVG picture or filter other than a blur) in a microtask the parse
  leaves, so a picture loaded is ready by the frame that shows it, and one
  of bitmaps once they are made. Its parse and this column together are
  what its parse cost before, when the recording ran inside it; flutter_svg
  compiles its picture inside its parse.
- First draw: recording a freshly parsed picture into a `Picture`, then
  rasterizing that at the device size (`Picture.toImage`). fluffy_svg's
  replays the recording made after the parse.
- Warm draw: what a frame costs once the picture is kept: fluffy_svg
  vector replays its cached `Picture`, the raster cache draws its bitmap,
  flutter_svg replays its `Picture`, jovial_svg paints its tree again.
- Rasterize once: the raster cache making the bitmap of a picture at its
  device size, once per size (it includes reading the bitmap back, which
  waits for the raster thread).

Illustrations are larger than 512 by 512 device pixels, so the raster
cache draws them as vectors, as the widget does; its row repeats the vector
figures.

#### Icons (101 files)

| Renderer | Parse | After parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once |
|---|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 175 | 63 | 13 | 45 | 2 | 36 |  |
| fluffy_svg raster cache | 175 | 63 | 13 | 45 | 5 | 19 | 92 |
| flutter_svg | 154 |  | 6 | 44 | 4 | 30 |  |
| jovial_svg | 141 |  | 11 | 46 | 6 | 32 |  |

#### Badges (14 files)

| Renderer | Parse | After parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once |
|---|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 288 | 394 | 9 | 235 | 2 | 219 |  |
| fluffy_svg raster cache | 288 | 394 | 9 | 235 | 6 | 19 | 465 |
| flutter_svg | 504 |  | 4 | 149 | 3 | 135 |  |
| jovial_svg | 371 |  | 130 | 148 | 117 | 125 |  |

Most badges blur their text's shadow with a filter. It is drawn as a layer
whose blur Skia applies as the recording is rasterized, so badges are
recorded too and their first draw replays the recording; the blur is
worked out again each time the vectors are rasterized, which is why the
vector rows' raster times are higher than flutter_svg's, while the raster
cache draws a bitmap.

#### Illustrations (8 files)

| Renderer | Parse | After parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once |
|---|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 948 | 1604 | 44 | 1071 | 3 | 1116 |  |
| fluffy_svg raster cache | 948 | 1604 | 44 | 1071 | 3 | 1116 | 181 |
| flutter_svg | 5119 |  | 26 | 1082 | 23 | 1007 |  |
| jovial_svg | 454 |  | 42 | 555 | 38 | 551 |  |

The illustrations range from 1 KB to 280 KB, so the median of eight files
says little. Each file's parse, after parse (fluffy_svg) and first draw,
in microseconds:

| File | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| flag_brazil | 948 + 2159 + 44 | 5119 + 26 |  |
| flag_ecuador | 2787 + 4341 + 151 | 18060 + 140 | 24994 + 926 |
| flag_mexico | 1815 + 2060 + 51 | 8233 + 42 | 14854 + 344 |
| flag_spain | 1718 + 1604 + 62 | 8283 + 60 | 13352 + 340 |
| flag_united_states | 183 + 201 + 14 | 392 + 6 | 254 + 42 |
| twemoji_ferris_wheel | 176 + 81 + 11 | 283 + 5 | 454 + 20 |
| twemoji_globe | 135 + 48 + 8 | 122 + 3 | 151 + 9 |
| twemoji_lion | 156 + 78 + 9 | 249 + 5 | 309 + 15 |
| **all eight** | 18840 | 41028 | 56064 |

jovial_svg could not read `flag_brazil`.

### Frames

`tool/svg_bench.sh frames`. Two scrolled views, as widgets, at device pixel
ratio 2: a 400 by 600 grid of 200 icons at 24 pixels (`FluffySvg.string`,
`SvgPicture.string`, `ScalableImageWidget`, and the same grid as font
glyphs for reference), and a 600 by 600 list of 60 rows each holding an icon
at 32 pixels, a badge 120 wide and an illustration 128 wide. A scene of
the glyph grid scrolled first and not counted (the first scenes of a
process run slower, whichever they are), then for each renderer, after 30
warm-up frames, 300 frames each scroll by 13.7 pixels; the pictures are
drawn for the pixel ratio the frames are rasterized at. UI time is the
frame's build, layout and paint recording (`tester.pump`); raster time is
the frame's layers rasterized at the device size
(`RenderRepaintBoundary.toImage`).

#### 200 icons

| Renderer | UI median | UI p90 | UI p99 | UI max | Raster median | Raster p90 | Raster p99 | Raster max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 1.22 | 2.08 | 2.25 | 2.96 | 1.30 | 1.37 | 1.49 | 1.62 |
| fluffy_svg vector | 1.18 | 2.05 | 2.53 | 2.65 | 3.77 | 3.93 | 4.05 | 5.06 |
| flutter_svg | 1.25 | 2.17 | 2.36 | 4.10 | 3.72 | 4.09 | 4.30 | 4.77 |
| jovial_svg | 1.19 | 2.17 | 2.42 | 2.46 | 3.77 | 3.89 | 4.04 | 4.79 |
| IconData glyphs | 1.16 | 2.07 | 2.23 | 2.26 | 1.61 | 1.68 | 1.74 | 2.65 |

The raster cache's bitmaps sit on whole device pixels and are drawn one
bitmap pixel to a device pixel without filtering, as glyphs and Flutter's
own raster cache are, so a grid of cached icons rasterizes faster than the
same icons as glyphs.

#### Mixed page

| Renderer | UI median | UI p90 | UI p99 | UI max | Raster median | Raster p90 | Raster p99 | Raster max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 0.38 | 1.35 | 7.73 | 8.67 | 1.70 | 1.75 | 1.81 | 1.83 |
| fluffy_svg vector | 0.34 | 1.27 | 6.55 | 7.36 | 6.19 | 8.74 | 9.35 | 9.67 |
| flutter_svg | 0.33 | 1.22 | 2.16 | 2.33 | 5.65 | 8.08 | 8.38 | 8.61 |
| jovial_svg | 0.26 | 0.66 | 1.51 | 1.99 | 5.64 | 8.05 | 8.41 | 8.48 |

In the mixed page the raster cache takes more UI time on the frames that
bring new pictures into view, where each new picture is rasterized once at
its size, and less raster time on every frame than the vector renderers: a
bitmap per picture instead of its paths. Every picture is drawn in a box
of the same size: given a width and a height, flutter_svg's widget keeps
the picture's aspect ratio at that height, so in earlier runs it drew the
badges 450 to 730 wide, overflowing the rows (its raster median was 12.64
ms then).

The older `tool/icon_bench.sh` times a frame of the same 200 icons drawn
straight onto a canvas (recording plus rasterizing):

```
BENCH flutter_svg          frame 5.306 ms (recording 0.232 ms)
BENCH IconData glyphs      frame 1.490 ms (recording 0.036 ms)
BENCH fluffy_svg vector    frame 5.352 ms (recording 0.236 ms)
BENCH fluffy_svg raster    frame 2.238 ms (recording 0.079 ms)
BENCH fluffy_svg atlas     frame 2.809 ms (recording 0.017 ms)
BENCH raster cache 71 bitmaps, 639 KiB
```

### CPU time and memory

`tool/svg_bench.sh cpu`. The same two views scrolled for 600 frames after
warm-up. CPU time is the process's user and system time
(`/proc/self/stat`) over the run; CPU % is that over the wall time. The test
harness renders each frame and then rasterizes it on the same thread, so
the run is bound to about one core for every renderer. RSS before and after
are the process's resident memory around the run; max RSS is the most any
frame ended with, and includes the harness's own picture of each frame (a
1200 by 1200 bitmap read back from the CPU rasterizer), which is the same
for every renderer. Dart heap is the heap in use after the run, read from
the VM service. Raster cache is the bytes of bitmaps fluffy_svg's raster
cache held at the end.

#### 200 icons

| Renderer | CPU time (ms) | Wall (ms) | CPU % | RSS before (MB) | RSS after (MB) | Max RSS (MB) | Dart heap (MB) | Raster cache (KiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 1630 | 1559 | 105 | 518 | 424 | 2716 | 133 | 637 |
| fluffy_svg vector | 3070 | 3019 | 102 | 524 | 430 | 2722 | 133 | 0 |
| flutter_svg | 2990 | 2943 | 102 | 510 | 420 | 2712 | 126 | 0 |
| jovial_svg | 3030 | 2991 | 101 | 512 | 420 | 2712 | 112 | 0 |

#### Mixed page

| Renderer | CPU time (ms) | Wall (ms) | CPU % | RSS before (MB) | RSS after (MB) | Max RSS (MB) | Dart heap (MB) | Raster cache (KiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 1390 | 1344 | 103 | 574 | 430 | 3885 | 130 | 4365 |
| fluffy_svg vector | 4140 | 4093 | 101 | 581 | 434 | 3889 | 130 | 0 |
| flutter_svg | 3790 | 3756 | 101 | 580 | 429 | 3884 | 120 | 0 |
| jovial_svg | 3660 | 3640 | 101 | 571 | 420 | 3875 | 113 | 0 |

## Reproducing

From the repository root, with Chrome installed:

```bash
dart pub get
# The resvg suite, outside the repository (the tools look in this place;
# RESVG_TESTS points elsewhere):
git clone --depth 1 https://github.com/linebender/resvg ~/.cache/brownfox_sp/svg/resvg
cd packages/fluffy_svg
python3 -I tool/make_image_cases.py      # the images areas (already committed)
tool/svg_compare.sh --update             # accuracy: Chrome recorded again, report in ~/.cache/brownfox_svg_compare
tool/svg_bench.sh all                    # costs, frames, CPU and memory: ~/.cache/brownfox_svg_bench
tool/icon_bench.sh                       # 200 icons drawn straight onto a canvas
```

`tool/svg_compare.sh FILTER` scores only the cases whose name holds FILTER.
Each tool takes the machine-wide bench lock and runs in a memory-capped
scope (`tool/mem_cap.sh`). The files in `benchmarks/` are the outputs of the
run above: `report.txt` and `report.json` (accuracy, per area and per
case), `bench.json` and `bench.txt` (costs, frames, CPU and memory),
`icon_bench.txt` and `machine.txt`.
