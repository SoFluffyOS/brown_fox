# fluffy_svg benchmarks

How closely fluffy_svg draws SVG as Chrome does, and what drawing costs,
measured against two other Flutter SVG renderers on the same files at the
same sizes. Unless a section says otherwise, the figures come from one run on
commit `55f689ce` (27 November 2026), accuracy and timings alike. The raw results are in
`benchmarks/` in the source repository.

## What was compared

| | Version |
|---|---|
| fluffy_svg | this repository, commit `55f689ce` |
| flutter_svg | 2.5.1 |
| jovial_svg | 1.1.31 |
| Headless Chrome (the reference) | 155.0.8059.84 |

Chrome's pictures of every case but the exports were recorded before
this machine's fonts changed (Chrome now sets emoji and Arabic in faces
the font recording the comparison draws fluffy_svg's text with does not
have); recorded again, a dozen emoji and Arabic text cases score 0.6 to
6.8 points worse for fluffy_svg, from the faces alone.

Machine: AMD Ryzen 9 7945HX (32 threads), 30 GB, Ubuntu 26.04.1 LTS, kernel
7.0.0-43. Flutter 3.50.0 (stable), Dart 3.14.0. All drawing runs in
`flutter_tester`, which rasterizes on the CPU and
runs Dart in JIT (debug) mode. The figures compare the renderers with one
another; they are not what a release build on a GPU would show, which the
[Release build timings](#release-build-timings) section measures.

## Accuracy

### Corpus

| Area | Cases | Source | Licence |
|---|---:|---|---|
| resvg | 1762 | The test suite of [resvg](https://github.com/linebender/resvg) (`crates/resvg/tests/tests`), checked out outside this repository | Apache-2.0 or MIT |
| badges | 14 | Real badges from shields.io, badgen.net and GitHub Actions, fetched once; URLs in `tool/corpus/badges/SOURCES.txt` in the source repository | as served by those sites |
| icons | 101 | Lumide's icons and the Material file and folder icons of its `lumide_material_icons` plugin (`tool/corpus/lumide_icons/SOURCES.txt` in the source repository) | Lumide's; Material icons Apache-2.0 |
| illustrations | 8 | Public-domain flags from Wikimedia Commons and three Twemoji pictures (`tool/corpus/illustrations/SOURCES.txt` in the source repository) | public domain; Twemoji CC BY 4.0 |
| exports | 29 | Files as icon sets, drawing programs, chart libraries and diagram tools export them: Font Awesome, Bootstrap Icons (with a sprite of `<symbol>`s shown by `<use>`), Tabler, Lucide and Simple Icons; Fluent emoji (Figma); Tango icons (Inkscape); Topcoat icons (Adobe Illustrator, DOCTYPE entities); matplotlib charts; a draw.io diagram. Sources in `tool/corpus/exports/SOURCES.txt` in the source repository | CC BY 4.0, MIT, ISC, CC0, public domain, Apache-2.0, Matplotlib License (each file's in SOURCES.txt) |
| images | 37 | Pictures embedded by `<image>` and `<feImage>`, made by `tool/make_image_cases.py` in the source repository | this repository |
| images-document | 6 | Files beside the document that its `<image>` elements name, made by the same script | this repository |

### Method

Each case is drawn at the same size by Chrome and by each renderer: the
width and height of its `<svg>` (or its `viewBox`, or 200 by 200), times 2
for badges, exports and images and times 4 for icons, at most 800 pixels a side.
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
| badges | 14 | 0.23% (14) | 84.22% (0) | 46.22% (0) |
| icons | 101 | 0.00% (101) | 0.43% (100) | 0.00% (101) |
| illustrations | 8 | 0.00% (8) | 0.33% (7) | 12.50% (7) |
| exports | 29 | 0.10% (28) | 0.14% (28) | 0.09% (28) |
| images | 37 | 0.01% (37) | 28.89% (2) | 21.41% (3) |
| images-document | 6 | 0.00% (6) | 50.21% (0) | 50.21% (0) |
| resvg/filters | 413 | 0.11% (400) | 26.25% (138) | 27.40% (122) |
| resvg/masking | 94 | 0.07% (93) | 20.36% (41) | 12.93% (59) |
| resvg/paint-servers | 158 | 0.00% (158) | 21.96% (84) | 16.63% (92) |
| resvg/painting | 310 | 0.12% (299) | 12.25% (162) | 12.43% (146) |
| resvg/shapes | 133 | 0.06% (131) | 23.24% (88) | 6.12% (109) |
| resvg/structure | 267 | 0.11% (263) | 22.13% (107) | 17.84% (131) |
| resvg/text | 387 | 0.50% (346) | 19.97% (11) | 14.05% (4) |
| **all** | 1957 | 0.17% (1884) | 20.11% (768) | 16.28% (802) |

The icons were scored again on 23 December 2026 (macOS 26.6, Flutter 3.50.4)
on a mid-grey page. Most of them are white, and until then they were drawn on a
white one, where a missing icon would have scored 0% too. fluffy_svg's score
did not change.

These tables compare Flutter's software renderer, which smooths edges with
the code Chrome uses. Impeller, which draws on a GPU, smooths them its own
way. In a release build on macOS, with the bitmaps the widget draws, the
icons in black differ from Chrome's by 0.19% at 24 pixels and 0.06% at 48.

The images area counts the `images` cases alone here; the report's own
`images` line adds the six of images-document.

What fluffy_svg still draws unlike Chrome is mostly text: Chrome draws
glyphs with subpixel (LCD) antialiasing, whose coloured edges differ from
fluffy_svg's grey ones by more than the threshold along every glyph (a
plain line of text scores about 0.4%, a badge 0.1% to 0.5%), and a few layouts are set apart
(characters along a path in a vertical writing mode, which Chrome sets a
pixel or two across from fluffy_svg, the glyph forms of a language an
element's `xml:lang` names, which Chrome picks a face for); then a few
`feTile` and `feImage` cases. `textLength` follows SVG 2's algorithm as
Chrome does, an inner element with a length of its own moving as one
character, and text after a `<textPath>` goes on from the end of its
path. Text is shaped a line at a time and each character
moved from where the line sets it, as Chrome shapes it, so joined and
right-to-left scripts keep their forms and order under `x`, `dx`, `dy`,
`rotate` and `<textPath>`; emoji are set in the color emoji font and
characters a font lacks in the face Chrome picks; decorations are filled
and stroked as the glyphs are.

### Filters per primitive

`feTurbulence`, the lighting primitives and lights, `feMorphology`,
`feConvolveMatrix`, `feDisplacementMap`, the tables of
`feComponentTransfer` and `feComposite`'s arithmetic are drawn by fragment shaders ported from the Skia
code Chrome draws them with.

| Group | Cases | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|---:|
| enable-background | 21 | 0.00% (21) | 2.04% (18) | 1.82% (18) |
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
| feGaussianBlur | 13 | 0.00% (13) | 0.90% (11) | 7.71% (5) |
| feImage | 28 | 0.45% (25) | 41.14% (0) | 41.30% (0) |
| feMerge | 3 | 0.00% (3) | 2.76% (2) | 6.04% (0) |
| feMorphology | 17 | 0.00% (17) | 5.12% (12) | 5.42% (12) |
| feOffset | 9 | 0.03% (9) | 11.18% (1) | 20.13% (2) |
| fePointLight | 4 | 0.33% (3) | 76.25% (0) | 76.12% (0) |
| feSpecularLighting | 8 | 0.00% (8) | 14.98% (0) | 14.98% (0) |
| feSpotLight | 12 | 0.11% (11) | 87.56% (0) | 87.56% (0) |
| feTile | 7 | 0.63% (6) | 42.31% (0) | 44.51% (0) |
| feTurbulence | 19 | 0.00% (19) | 25.54% (0) | 26.49% (0) |
| filter | 78 | 0.19% (74) | 17.46% (33) | 20.44% (14) |
| filter-functions | 44 | 0.06% (44) | 10.60% (21) | 10.88% (20) |
| flood-color | 7 | 0.00% (7) | 92.16% (0) | 92.16% (0) |
| flood-opacity | 2 | 0.00% (2) | 92.16% (0) | 92.16% (0) |

### Text per group

Text is set in the fonts Chrome picks on this machine. `<textPath>`,
`baseline-shift` and vertical writing modes are drawn as Chrome draws
them.

| Group | Cases | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|---:|
| alignment-baseline | 19 | 0.61% (15) | 11.20% (0) | 11.48% (0) |
| baseline-shift | 22 | 0.28% (22) | 15.96% (0) | 15.96% (0) |
| color-font | 10 | 0.17% (10) | 14.43% (0) | 5.18% (0) |
| direction | 2 | 0.32% (2) | 10.41% (0) | 10.41% (0) |
| dominant-baseline | 22 | 0.55% (20) | 9.66% (0) | 9.15% (0) |
| font | 2 | 0.05% (2) | 28.46% (0) | 27.92% (0) |
| font-family | 13 | 0.37% (13) | 9.67% (0) | 13.63% (0) |
| font-kerning | 3 | 0.39% (3) | 9.04% (0) | 9.04% (0) |
| font-size | 20 | 0.50% (19) | 41.10% (2) | 19.21% (1) |
| font-size-adjust | 1 | 0.10% (1) | 28.39% (0) | 28.39% (0) |
| font-stretch | 3 | 0.36% (3) | 14.65% (0) | 14.65% (0) |
| font-style | 3 | 0.36% (3) | 14.75% (0) | 14.80% (0) |
| font-variant | 2 | 0.49% (2) | 28.46% (0) | 28.46% (0) |
| font-variation-settings | 14 | 0.45% (14) | 16.04% (0) | 16.02% (0) |
| font-weight | 12 | 0.77% (12) | 23.92% (0) | 23.97% (0) |
| glyph-orientation-horizontal | 1 | 0.31% (1) | 9.44% (0) | 9.44% (0) |
| glyph-orientation-vertical | 1 | 0.21% (1) | 9.20% (0) | 9.20% (0) |
| kerning | 2 | 0.42% (2) | 15.54% (0) | 15.54% (0) |
| lengthAdjust | 4 | 0.28% (4) | 12.64% (0) | 13.30% (0) |
| letter-spacing | 12 | 0.44% (10) | 14.41% (0) | 14.41% (0) |
| text | 44 | 0.34% (41) | 37.26% (0) | 16.98% (0) |
| text-anchor | 15 | 0.59% (13) | 30.36% (0) | 12.80% (0) |
| text-decoration | 22 | 0.20% (21) | 41.86% (0) | 14.12% (0) |
| text-rendering | 5 | 0.73% (3) | 31.35% (0) | 31.35% (0) |
| textLength | 12 | 0.50% (12) | 17.88% (0) | 17.88% (0) |
| textPath | 46 | 1.06% (31) | 3.43% (7) | 6.44% (0) |
| tref | 11 | 0.09% (11) | 13.52% (2) | 13.41% (2) |
| tspan | 32 | 0.37% (29) | 19.14% (0) | 16.57% (1) |
| unicode-bidi | 1 | 0.56% (1) | 3.43% (0) | 3.43% (0) |
| word-spacing | 7 | 0.51% (7) | 6.02% (0) | 6.02% (0) |
| writing-mode | 24 | 0.65% (18) | 18.56% (0) | 14.56% (0) |

### Per case

The badges were 0.88% to 2.40% before text in `text-rendering:
geometricPrecision`, which every shields.io badge asks for, was drawn as
Chrome draws it, unhinted: hinted, the top and bottom of every glyph
stood on a whole pixel, half a pixel from Chrome's, which the subpixel
antialiasing they had been put down to accounts for a tenth to a fifth of.
Files a tool exported are drawn about as closely by all three renderers;
the draw.io diagram, whose labels Chrome lays out as HTML and fluffy_svg
draws from the pictures draw.io leaves as their fallback, differs most.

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
| build_passing | 0.16% | 91.26% | 51.63% |
| coverage | 0.12% | 92.20% | 51.15% |
| discord | 0.10% | 92.76% | 49.42% |
| downloads | 0.19% | 91.62% | 51.83% |
| flat_square | 0.13% | 90.95% | 45.95% |
| for_the_badge | 0.12% | 94.02% | 22.91% |
| github_actions | 0.72% | 37.57% | 33.96% |
| license_mit | 0.26% | 91.81% | 52.20% |
| logo_github | 0.54% | 90.11% | 45.52% |
| npm_version | 0.23% | 93.39% | 50.38% |
| plastic | 0.32% | 90.45% | 57.38% |
| pub_version | 0.26% | 92.98% | 48.80% |
| social | 0.00% | 88.44% | 44.91% |

#### illustrations

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| flag_brazil | 0.00% | 0.01% | 100.00% |
| flag_ecuador | 0.00% | 0.00% | 0.00% |
| flag_mexico | 0.00% | 2.61% | 0.00% |
| flag_spain | 0.00% | 0.00% | 0.00% |
| flag_united_states | 0.00% | 0.00% | 0.00% |
| twemoji_ferris_wheel | 0.00% | 0.00% | 0.00% |
| twemoji_globe | 0.00% | 0.00% | 0.00% |
| twemoji_lion | 0.00% | 0.00% | 0.00% |

#### exports

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| ai_topcoat_brush | 0.00% | 0.00% | 0.00% |
| ai_topcoat_chat | 0.00% | 0.00% | 0.00% |
| ai_topcoat_home | 0.00% | 0.00% | 0.00% |
| bi_alarm | 0.78% | 0.78% | 0.00% |
| bi_bootstrap_fill | 0.00% | 0.00% | 0.00% |
| bi_sprite_uses | 0.02% | 0.02% | 0.00% |
| fa_face_smile | 0.30% | 0.30% | 0.01% |
| fa_github | 0.07% | 0.07% | 0.07% |
| fa_house | 0.00% | 0.00% | 0.00% |
| fluent_grinning | 0.00% | 0.00% | 0.00% |
| fluent_rocket | 0.00% | 0.12% | 0.12% |
| k8s_components | 1.10% | 2.21% | 2.26% |
| lucide_chart_pie | 0.35% | 0.35% | 0.00% |
| lucide_house | 0.00% | 0.00% | 0.00% |
| mpl_canonical | 0.00% | 0.00% | 0.00% |
| mpl_imshow | 0.00% | 0.00% | 0.00% |
| mpl_scatter | 0.00% | 0.00% | 0.00% |
| mpl_test_alpha | 0.00% | 0.13% | 0.13% |
| mpl_text_alignment | 0.00% | 0.00% | 0.00% |
| mpl_titles | 0.00% | 0.00% | 0.00% |
| si_flutter | 0.00% | 0.00% | 0.00% |
| si_github | 0.00% | 0.00% | 0.00% |
| tabler_heart_filled | 0.17% | 0.17% | 0.00% |
| tabler_home | 0.00% | 0.00% | 0.00% |
| tango_accessories-calculator | 0.00% | 0.00% | 0.00% |
| tango_internet-web-browser | 0.00% | 0.00% | 0.00% |
| tango_office-calendar | 0.00% | 0.00% | 0.00% |
| tango_utilities-terminal | 0.00% | 0.00% | 0.00% |
| tango_weather-storm | 0.00% | 0.00% | 0.00% |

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
the median over the files of each file's median. Before any is timed,
each renderer draws every file of every set ten times: Dart runs in JIT
mode here, and code that only some files reach is compiled well only
after many calls, so without it a renderer's figures for one set moved
with how much of its code the sets before had run (before this warm-up,
every renderer's figures were 1.5 to 2 times these).

- Parse: text to a drawable picture. fluffy_svg parses, styles with the CSS
  cascade and lays out text; flutter_svg's loader parses and compiles to a
  `Picture` (its cache cleared each run); jovial_svg parses into its tree.
- After parse: what runs after the parse returns and before the first
  draw (the bench awaits a microtask, then, for a document that shows
  pictures, makes them, as the widget asks only of such a document). fluffy_svg records a picture that does not depend on the size it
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
- Main thread to first frame: for each run, parse, after parse and the
  first draw's recording together, what the main thread spends before the
  frame that first shows the picture (rasterizing runs on the raster
  thread); the median over the files of each file's median, so not the sum
  of the columns before it.

Illustrations are larger than 512 by 512 device pixels, so the raster
cache draws them as vectors, as the widget does; its row repeats the vector
figures.

#### Icons (101 files)

| Renderer | Parse | After parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once | Main thread to first frame |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 20 | 29 | 4 | 38 | 2 | 29 |  | 53 |
| fluffy_svg raster cache | 20 | 29 | 4 | 38 | 4 | 15 | 73 | 53 |
| flutter_svg | 90 |  | 3 | 41 | 2 | 27 |  | 93 |
| jovial_svg | 93 |  | 8 | 37 | 3 | 27 |  | 101 |

#### Badges (14 files)

| Renderer | Parse | After parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once | Main thread to first frame |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 43 | 160 | 5 | 262 | 5 | 19 |  | 215 |
| fluffy_svg raster cache | 43 | 160 | 5 | 262 | 5 | 17 | 502 | 215 |
| flutter_svg | 339 |  | 4 | 257 | 3 | 212 |  | 343 |
| jovial_svg | 205 |  | 112 | 120 | 96 | 120 |  | 324 |

Most badges blur their text's shadow with a filter. It is drawn as a layer
whose blur Skia applies as the recording is rasterized, so badges are
recorded too and their first draw replays the recording. The blur would be
worked out again each time the vectors are rasterized, so the widget draws
a small picture a filter blurs from the raster cache's bitmap with
`rasterize: false` too, and the vector row's warm draw does the same; its
first draw, rasterized once, still blurs. Text set in fonts that do not
change is shaped once for every picture that sets the same string in the
same style, the paragraph each string, style and paint is drawn with is
kept (`SvgShapeCache`, bounded, least recently used first out), and a
`<text>` holding characters alone is laid out once for every picture that
sets them at the same positions in the same style, so the words badges
share, and the shadows they repeat them in, are set once.

fluffy_svg takes the least main-thread time to the first frame of the
three for icons (53 us against 93 and 101) and badges (215 against 343 and
324). A picture whose elements all stand where elements of a picture
styled before stood (the same names, the same attributes that can reach a
style, and the same of their ancestors, under the same sheet) takes their
styles without a style engine, as do the copies its `<use>` elements show
(`SvgStyleMemo`). A sheet of the picture's own is remembered so when its
selectors read only names, ids, classes, ancestors and states, ids and
classes then telling places apart: the social badge, which carries one,
parses in 49 us and reaches its first frame in 261 us, against 409 with
flutter_svg and 408 with jovial_svg. Only a picture unlike any before is styled
by the cascade, whose engine reads the user-agent rule index built once
for the process. What is left of a badge's main thread is mostly
recording its shapes, gradient and clip, and drawing its text and the
blur of its shadow from the kept layouts and paragraphs.

#### Illustrations (8 files)

| Renderer | Parse | After parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once | Main thread to first frame |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 82 | 344 | 10 | 1055 | 4 | 1032 |  | 436 |
| fluffy_svg raster cache | 82 | 344 | 10 | 1055 | 4 | 1032 | 175 | 436 |
| flutter_svg | 1901 |  | 23 | 1021 | 21 | 1028 |  | 1924 |
| jovial_svg | 441 |  | 42 | 599 | 33 | 586 |  | 457 |

The illustrations range from 1 KB to 280 KB, so the median of eight files
(fluffy_svg 436 us to the first frame, flutter_svg 1924, jovial_svg 457)
says little. Copies a `<use>` shows that are alike are recorded once and
replayed, as the flag of Brazil's 27 stars, each a dozen elements deep. Each file's parse, after parse (fluffy_svg) and first draw,
in microseconds:

| File | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| flag_brazil | 68 + 344 + 7 | 1901 + 23 |  |
| flag_ecuador | 1037 + 3404 + 129 | 15073 + 141 | 24042 + 923 |
| flag_mexico | 684 + 3110 + 43 | 8800 + 44 | 14008 + 272 |
| flag_spain | 664 + 1543 + 59 | 8083 + 63 | 13123 + 401 |
| flag_united_states | 82 + 217 + 10 | 467 + 7 | 239 + 42 |
| twemoji_ferris_wheel | 35 + 66 + 5 | 271 + 5 | 441 + 16 |
| twemoji_globe | 23 + 36 + 3 | 119 + 3 | 140 + 8 |
| twemoji_lion | 31 + 72 + 6 | 223 + 7 | 307 + 19 |
| **all eight** | 11678 | 35230 | 53981 |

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
| fluffy_svg raster cache | 1.15 | 1.97 | 2.11 | 3.51 | 1.31 | 1.40 | 1.54 | 1.64 |
| fluffy_svg vector | 1.15 | 2.09 | 2.28 | 2.38 | 3.77 | 3.91 | 4.10 | 4.26 |
| flutter_svg | 1.16 | 2.15 | 2.34 | 2.41 | 3.62 | 3.74 | 3.88 | 4.55 |
| jovial_svg | 1.13 | 2.11 | 2.30 | 2.42 | 3.76 | 3.92 | 4.04 | 4.21 |
| IconData glyphs | 1.08 | 1.94 | 2.13 | 2.21 | 1.64 | 1.73 | 1.91 | 2.15 |

The raster cache's bitmaps sit on whole device pixels and are drawn one
bitmap pixel to a device pixel without filtering, as glyphs and Flutter's
own raster cache are, so a grid of cached icons rasterizes faster than the
same icons as glyphs.

#### Mixed page

| Renderer | UI median | UI p90 | UI p99 | UI max | Raster median | Raster p90 | Raster p99 | Raster max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 0.37 | 1.09 | 5.65 | 6.70 | 1.73 | 1.89 | 2.10 | 2.23 |
| fluffy_svg vector | 0.34 | 1.03 | 5.04 | 6.02 | 5.25 | 7.46 | 7.72 | 7.89 |
| flutter_svg | 0.33 | 1.23 | 1.84 | 2.07 | 6.34 | 8.87 | 9.44 | 9.67 |
| jovial_svg | 0.26 | 0.66 | 1.66 | 2.46 | 5.51 | 7.93 | 8.29 | 8.36 |

In the mixed page the raster cache takes more UI time on the frames that
bring new pictures into view, where each new picture is rasterized once at
its size, and less raster time on every frame than the vector renderers: a
bitmap per picture instead of its paths. fluffy_svg's vector widgets draw
the blurred badges from bitmaps too, which is why their raster time is
below flutter_svg's and the raster cache holds some bitmaps for them. Every picture is drawn in a box
of the same size: given a width and a height, flutter_svg's widget keeps
the picture's aspect ratio at that height, so in earlier runs it drew the
badges 450 to 730 wide, overflowing the rows (its raster median was 12.64
ms then).

The older `tool/icon_bench.sh` times a frame of the same 200 icons drawn
straight onto a canvas (recording plus rasterizing):

```
BENCH flutter_svg          frame 5.321 ms (recording 0.219 ms)
BENCH IconData glyphs      frame 1.487 ms (recording 0.031 ms)
BENCH fluffy_svg vector    frame 5.358 ms (recording 0.238 ms)
BENCH fluffy_svg raster    frame 2.214 ms (recording 0.077 ms)
BENCH fluffy_svg atlas     frame 2.821 ms (recording 0.017 ms)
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
| fluffy_svg raster cache | 1580 | 1521 | 104 | 659 | 663 | 2677 | 127 | 637 |
| fluffy_svg vector | 3010 | 2959 | 102 | 666 | 667 | 2681 | 119 | 0 |
| flutter_svg | 2960 | 2898 | 102 | 668 | 669 | 2683 | 131 | 0 |
| jovial_svg | 3070 | 3002 | 102 | 668 | 669 | 2683 | 128 | 0 |

#### Mixed page

| Renderer | CPU time (ms) | Wall (ms) | CPU % | RSS before (MB) | RSS after (MB) | Max RSS (MB) | Dart heap (MB) | Raster cache (KiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 1420 | 1376 | 103 | 660 | 671 | 3834 | 130 | 4365 |
| fluffy_svg vector | 3600 | 3558 | 101 | 662 | 672 | 3836 | 128 | 426 |
| flutter_svg | 4190 | 4164 | 101 | 666 | 672 | 3836 | 123 | 0 |
| jovial_svg | 3670 | 3647 | 101 | 658 | 668 | 3831 | 120 | 0 |

## Release build timings

What the renderers cost in a Linux app compiled ahead of time and drawing on
a GPU, which the tables above, taken in JIT mode on the CPU, are not
(27 November 2026, fluffy_svg at `213ca4be`, after the work on its first
loads; the software runs at `8fea6e0f`; Flutter
3.50.0, Dart 3.14.0, the machine above with Mesa 26.0.8 and sway 1.11).

### Method

One Flutter app, built with `flutter build linux --profile` and with
`--release`, shows the same 101 icons, 14 badges and 8 illustrations as the
tables above, from assets, at the same sizes and device pixel ratio 2. A
process runs one renderer; the three renderers alternate, three runs each
(five for the software runs), and every figure below is the median over the
runs. Under the lock, in a memory-capped scope, with nothing else of the
benchmarks running. The GPU runs pin the app to the eight cores of one of
the processor's two dies (`BENCH_CPUS=0-7`): left to the scheduler, a
run whose threads straddle the dies took up to 30% longer for the same
files, so the medians of unpinned runs were two populations.

- Costs per file are timed on the main isolate. The main-thread time is the
  thread's own CPU time (`CLOCK_THREAD_CPUTIME_ID`) from the text to a
  recorded picture, and the wall time is the same stretch on the clock. They
  differ where a renderer parses on another isolate: flutter_svg's loader
  always does in an AOT app (`flutter_test` runs that inline, which is how
  the tables above ran it), and fluffy_svg does for a file of 32K
  characters or more (`SvgSettings.backgroundParseThreshold`), the three
  large flags here; the main thread then only takes the result and
  records the picture. Warm is 7 loads of each file after two passes over
  the corpus, the first dropped, the median over the files of each file's
  median. The files are loaded so twice, in name order and then in the
  reverse order, and of each file the pass with the lower median counts:
  for some tens of milliseconds after a scavenge that promotes enough, the
  collector marks the old generation alongside, and everything the main
  thread runs then takes about 30% longer; which files that fell on
  changed from process to process, and two of the badges measured 30%
  slower in four runs of five. Cold is the first load of each file in a
  fresh process, in name order, so it holds the first use of fonts and
  caches. The first file of the process is the first of these, the icon
  `alert-circle`, loaded a second after `runApp` with nothing of the
  renderer run before it; with `BENCH_WARMUP=1` the app calls
  `FluffySvg.warmUp()` before `runApp`, and its own main-thread time is
  reported apart (three runs of each build). A picture's size
  is read from its text with a pattern, so no renderer has met the file
  before it is timed. (The first version of these tables parsed each file
  with fluffy_svg for its size, and that parse's recording, scheduled for
  later, ran inside the other renderers' timings: flutter_svg's and
  jovial_svg's costs there were too high by fluffy_svg's recording, and
  fluffy_svg's cold ones too low.)
- Frames are the two scrolled views of the Frames section (200 icons, and
  60 rows of an icon, a badge and an illustration) as widgets in a 600 by
  600 window, 30 warm-up frames and 300 frames each scrolled by 13.7 pixels.
  UI time and raster time of each frame are the build and raster durations
  Flutter reports (`FrameTiming`); frame is its whole span, from the start
  of the build to the end of rasterizing.

The app runs under a headless sway (wlroots' headless backend, Wayland, no
display or window on a screen). Flutter 3.50 draws with Impeller's OpenGL ES
backend on Linux. In the GPU runs that is Mesa's radeonsi on the machine's
AMD Radeon RX 7600M XT, through the render node sway's own renderer uses
too; the session's `eglinfo` names it for the Wayland platform, which the
app uses, and the GPU's busy counter moved during the runs. The software runs are the same builds with
`LIBGL_ALWAYS_SOFTWARE=1` and sway's pixman renderer: Mesa's llvmpipe
rasterizes on the CPU there. The text of the badges is set in the fonts
fontconfig picks, where the `flutter_tester` runs above draw it in the test
font, so the badge figures are not those of the JIT tables.

### Main thread to a drawable picture

Microseconds, parse and what runs after it (fluffy_svg's recording) and the
first recording, on the main thread, median over the files of a set.

| Renderer | Icons | Badges | Illustrations |
|---|---:|---:|---:|
| fluffy_svg | 26 | 89 | 215 |
| flutter_svg | 46 | 95 | 261 |
| jovial_svg | 79 | 166 | 934 |

The release build gives the same order: fluffy_svg 25, 88 and 205,
flutter_svg 36, 83 and 244, jovial_svg 79, 160 and 930. fluffy_svg takes
the least main thread for an icon and for the median illustration, and
for a badge it is level with flutter_svg, whose main thread only decodes
what its isolate compiled (6 microseconds more in the profile build, 5
less in the release build). The first load of each file in a process
(cold) takes:

| Renderer | Icons | Badges | Illustrations | First file of the process |
|---|---:|---:|---:|---:|
| fluffy_svg | 27 | 461 | 360 | 447 |
| fluffy_svg after `FluffySvg.warmUp()` | 31 | 446 | 358 | 221 |
| flutter_svg | 54 | 155 | 259 | 142 |
| jovial_svg | 94 | 355 | 2013 | 451 |

fluffy_svg's first files are from the runs after `1616d7e0` (see below),
which left its other figures as they were.

Cold, flutter_svg takes the least main thread for a badge, an
illustration and the first file of a process, where fluffy_svg parses,
styles and lays out text on the main thread and flutter_svg's isolate
does the first two:

- A badge met after the first few costs fluffy_svg 0.29 to 0.5 ms where
  its later loads cost 0.09 (flutter_svg: 0.12 to 0.19 ms, later 0.09 to
  0.1); the median moves between 0.41 and 0.47 ms from one session of
  runs to the next. About 0.2 ms of the difference is its two strings,
  new to the process. Each is shaped once (a paragraph laid out, about 30
  microseconds on a first load, and a box read for each character), then
  laid out in the three inks a badge draws it in (its shadow, blurred and
  plain, and the text, about 12 microseconds each); later loads find all
  of it kept. Those paragraphs are the floor with Flutter's text engine:
  `textLength` spaces the characters by the room their shaped advances
  leave, so a string is shaped before its inks are laid out with that
  spacing, and a paragraph's paint is part of it. Reading the advance of
  a plain run as a whole rather than character by character saved about
  2 microseconds a character, and was lost again where `textLength`
  squeezes the characters, whose ends then have to be read one by one;
  the Dart around the paragraphs is a third of the cost and spread over
  a dozen steps of a few microseconds each. flutter_svg lays out its
  three paragraphs a string on every load, so new strings cost it about
  30 microseconds more than old ones. The rest, 0.05 to 0.1 ms, is
  styling a document like none before it, which later loads take from
  the styles of the first: of it, parsing the one to three presentation
  attributes a badge brings that none before it had takes 7 to 17
  microseconds, and the rest is the cascade running on data the
  processor has not met.
- One paragraph for every ink of a string, laid out in one colour and
  drawn in each through a colour filter on a layer, was tried and left
  out. Skia draws such a paragraph pixel for pixel as one laid out in
  the colour only when both colours have the same top three bits in
  each channel (it adjusts a glyph's coverage to its colour); Impeller
  rasterizes glyphs alike in every colour on Linux, but drew the badges
  up to 70 of 255 apart at the glyphs' edges through the layer; and the
  layers cost the main thread more than the paragraphs they saved (new
  strings 292 to 310 microseconds a badge, warm loads 70 to 79). What
  was kept: a string whose characters are not spread by `textLength` is
  shaped in its fill, when that is a colour, and drawn with that
  paragraph, one paragraph less for each new string (the badges with
  their `textLength` removed, new strings: 258 to 242 microseconds).
- The median illustration is `flag_brazil`, the first of its set: its
  first load styles the document and its 54 `<use>` copies and reads its
  paths, which later loads find read.
- The first file pays once for the first cascade (about 0.2 ms), the
  first recording (about 0.09 ms), the first presentation attributes and
  the atom tables. `FluffySvg.warmUp()` draws a small built-in picture
  (a sheet, presentation attributes, paths of every command, shapes,
  transforms, gradients, a clip, `<use>` and strokes) to pay most of it
  when an app chooses: it takes about 0.92 ms of the main thread itself,
  and the first file then costs 0.21 to 0.22 ms in both builds. Parsing the same
  picture on the parse isolate as well, so the main isolate would find
  the code paged in, saved a further 14 microseconds for 3 ms of wall
  time and an isolate kept alive, and was left out. Which of the later
  cold loads the collector's marking falls on (see Method) moves with
  what ran before them: after a warm-up it fell on `flag_mexico` in some
  runs, so the cold figures above the warm-up row come from runs
  without one. The SVG user-agent sheet, which the first file parsed
  (about 0.2 ms, the selector and declaration parsers' code running for
  the first time), is made in code (`1903de3e`, checked against parsing
  its text), and a plain colour, number or `none` of a paint, opacity or
  stroke width is taken without parsing the property definitions it
  meets, which a first `fill` paid for (the definition of `<color>`,
  about 70 microseconds).

Text costs once per process, not per weight, since fluffy_svg resolves
each `font-family` list itself (first loads of the five badges whose text
meets a list for the first time: 6.4, 3.8, 1.9, 1.1 and 0.4 ms, where
Flutter's text engine took 49 to 52 ms each when given the whole list
with its generic `sans-serif`). The release build's cold figures:
fluffy_svg 26, 436, 344 and 453 (207 after a warm-up, which took
0.92 ms); flutter_svg 44, 161, 245 and 157; jovial_svg 93, 342, 1918
and 466.

The first file of a process (`1616d7e0`, against `14243964`, the same
pinned runs, eight of each, alternating) takes 444 microseconds of the
main thread where it took 488, and `FluffySvg.warmUp()` 922 where it took
962; the warm and cold loads of the three sets are as they were. An atom
table had kept a map beside its slots that held every name a second time,
and the property and keyword names were found through maps built at their
first lookup; names are now found through slots alone, which the first
picture fills with some three hundred names. Of what the first file still
pays, timed in a build that warms one part at a time: about 0.1 ms is
memory new to the process (the first icon allocates about 170 KB, and
allocating 2 MB of garbage beforehand took its page faults from 58 to 12
and 0.13 ms off it); about 0.14 ms is the Dart VM's own work on code run
for the first time, which a sampling profile shows with no Dart frame
under it; and the const tables its first declarations look names up in
build their indexes, about 0.05 ms over a dozen tables. No step left is
worth more than about 30 microseconds on its own.

Against fluffy_svg before the previous round (`f3c9e344`, the same pinned runs,
three of each, alternating), warm icons, badges and illustrations took
26, 90 and 214 microseconds, now 26, 91 and 211; cold 30, 462 and 360,
now 30, 425 and 354; raster and frame times of both views are the same.
Before that, the first-load work (`1903de3e`, `70175849`) had taken the
first file from 666 to 505 microseconds and a cold illustration from 396
to 355: the SVG user-agent sheet made in code, plain paint values taken
without the property definitions, and a `<use>` found to lead to no
cycle kept so for the document, where `flag_brazil` had spent a quarter
of its drawing searching its copies.

The picture's wall time, from the text to a recorded picture, is where a
parse isolate shows:

| Renderer | Icons | Badges | Illustrations |
|---|---:|---:|---:|
| fluffy_svg | 25 | 88 | 213 |
| flutter_svg | 1243 | 1370 | 2980 |
| jovial_svg | 78 | 164 | 932 |

flutter_svg's main thread is freed for the parse, and its picture arrives
about 1.2 ms later for an icon. fluffy_svg parses a small file in place,
and a large one on its parse isolate (kept for the process while there
is work, so a parse pays no isolate start); the eight illustrations one
by one, main-thread time and wall time:

| File | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| flag_brazil | 215 / 213 | 261 / 2980 | 934 / 932 |
| flag_ecuador | 2276 / 8300 | 1321 / 15601 | 25244 / 25304 |
| flag_mexico | 755 / 3681 | 503 / 9573 | 14192 / 14294 |
| flag_spain | 924 / 4464 | 593 / 8180 | 13209 / 13327 |
| flag_united_states | 98 / 97 | 87 / 1448 | 160 / 159 |
| twemoji_ferris_wheel | 75 / 74 | 64 / 1393 | 453 / 451 |
| twemoji_globe | 31 / 30 | 46 / 1251 | 124 / 123 |
| twemoji_lion | 63 / 61 | 58 / 1350 | 302 / 301 |

On the three large flags (117 to 279K characters) fluffy_svg's main thread
records a picture from paths its isolate already read: 0.8 to 2.3 ms,
where parsing them in place took 2.0 to 4.3 ms, against flutter_svg's 0.5
to 1.3, and the picture is there in about half of flutter_svg's wall time.
Parsing on the isolate costs the main thread less than parsing in place
from about 8K characters for files of paths, and about 1.2 ms more wall
time; 32K keeps every icon and badge in place, drawn in the frame that
shows it.

### Frames

Milliseconds, median over the runs; the GPU figures are of the pinned runs
above, the software ones of `8fea6e0f`. UI time is 0.06 to 0.18 ms for every
renderer in both views on the GPU (0.14 to 0.43 in software) and does not
tell them apart; raster and frame time do.

200 icons:

| Renderer | GPU: raster median | GPU: raster p99 | GPU: frame median | Software: raster median | Software: raster p99 | Software: frame median |
|---|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 0.93 | 1.35 | 2.78 | 6.1 | 7.2 | 8.5 |
| fluffy_svg vector | 1.59 | 1.91 | 3.40 | 10.4 | 12.3 | 12.8 |
| flutter_svg | 1.54 | 1.83 | 3.41 | 9.3 | 10.7 | 11.7 |
| jovial_svg | 1.61 | 2.46 | 3.47 | 11.7 | 14.4 | 14.0 |

Mixed page:

| Renderer | GPU: raster median | GPU: raster p99 | GPU: frame median | Software: raster median | Software: raster p99 | Software: frame median |
|---|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 0.62 | 0.88 | 2.36 | 4.6 | 5.5 | 6.7 |
| fluffy_svg vector | 3.40 | 6.49 | 5.13 | 25.2 | 46.3 | 43.6 |
| flutter_svg | 3.66 | 7.31 | 5.35 | 36.6 | 65.0 | 66.5 |
| jovial_svg | 3.54 | 6.47 | 5.29 | 28.3 | 48.0 | 49.8 |

On the GPU the three vector renderers rasterize alike (the same paths and
fills reach Impeller), and the raster cache, one bitmap per picture, takes
a sixth of the raster time of the mixed page and 0.6 of the icons'. In
software, where the pixels are counted, fluffy_svg's vector pictures are
the fastest of the three on the mixed page (25 ms against 28 and 37) and
flutter_svg the fastest on the icons (9.3 against 10.4 and 11.7); the cache
is 1.5 to 1.9 times faster than the others on the icons and 5 to 8 times on
the mixed page. The frames that bring a picture
into view are the slow ones for every renderer (the frame median is
2.4 ms with the cache and the p99 over 8 ms). The p99 UI time of the
mixed page is 0.28 ms for fluffy_svg's raster cache and 0.27 ms for its
vectors, against flutter_svg's 0.28 and jovial_svg's 1.76; it was 1.5 ms
for fluffy_svg when the large flags were parsed in the frames that showed
them.

### Caveats

- The headless backend draws to no screen. The frame figures are the
  durations the app reports, not what a monitor shows, and with the GPU the
  raster time ends when the raster thread has handed the frame to the
  driver, so it undercounts what the GPU still does. Software rasterizing
  counts all of it, and ranks the renderers as the GPU does.
- The GPU is the machine's only one, and the desktop session used it during
  the runs (the busy counter's median, when not zero, was 8%). One GPU, one
  Impeller backend (OpenGL ES) and Linux only: Android, macOS, Windows, the
  Vulkan and Metal backends and the Skia backend were not measured.
- The profile build is AOT code with timeline events; the release build
  (three runs) agrees with it to within 6% for fluffy_svg's costs and
  jovial_svg's warm ones, and flutter_svg's are up to 20% lower in it
  (icons). Between the three runs of the profile build, the median of a
  warm cost moves by up to 6% for fluffy_svg, 5% for jovial_svg and 16%
  for flutter_svg's illustrations; cold costs move up to 7% for
  fluffy_svg, 27% for flutter_svg's badges and 24% for jovial_svg's first
  file; the medians of raster and frame times move by up to 5% on the
  GPU. The minimum and maximum of
  every figure are in the harness's output.
- How fluffy_svg resolves font lists was measured on Linux alone, where
  fontconfig answers for the generic families; elsewhere the generic
  family goes to the text engine by name, as before. Two badges then
  measured about 30% slower warm in four runs of five (downloads 114 to
  152 microseconds, flat_square 52 to 68): the collector's marking (see
  Method) had come to fall on them; timed in two passes they cost what
  the badges around them do.
- The costs are the main thread's own CPU time over one picture, not a
  frame: a page that loads many pictures at once adds the parses, and a
  renderer that parses elsewhere hides them from the main thread but not from
  the time the picture shows.

### macOS

The same measurement in a release build on an Apple M2 Pro (macOS 26.6,
Flutter 3.50.4, 23 December 2026), three runs each, the renderers
alternating. Microseconds, the median file of each area: the main thread's own
CPU time, and the time until the picture is ready to draw.

| Area | fluffy_svg main | flutter_svg main | fluffy_svg ready | flutter_svg ready |
|---|---:|---:|---:|---:|
| Icons, warm | 22 | 43 | 21 | 200 |
| Badges, warm | 83 | 125 | 84 | 381 |
| Illustrations, warm | 171 | 177 | 170 | 1139 |
| Exports, warm | 98 | 60 | 101 | 408 |
| Icons, first load | 37 | 61 | 36 | 287 |
| Badges, first load | 539 | 223 | 539 | 537 |
| Illustrations, first load | 368 | 210 | 410 | 1318 |
| Exports, first load | 224 | 76 | 223 | 451 |

## Size

What each renderer adds to a release app (Flutter 3.50.0, 27 November
2026). Four apps made by `flutter create --empty` are the same but for the
two widgets they show: two `SizedBox`es in the app without pictures, and in
the others the same two files from assets, a 24 by 24 icon and a card with
a `<style>` sheet, a gradient, text and a blur, through
`FluffySvg.asset`, `SvgPicture.asset` and jovial_svg's
`ScalableImageWidget`. None uses `material`. Each is built with
`flutter build apk --release --target-platform android-arm64 --analyze-size`
and `flutter build linux --release --analyze-size`; the table gives what
each adds to the app without pictures. Dart code is the AOT snapshot as the
size analysis counts it, not the length of `libapp.so`, whose sections are
padded (flutter_svg's and jovial_svg's are the same length on Android); the
APK is the whole file, assets compressed.

| Renderer | APK | Dart code, Android | Dart code, Linux | Assets |
|---|---:|---:|---:|---:|
| fluffy_svg | 1367 KB | 1321 KB | 1479 KB | 88 KB (22 KB compressed) |
| fluffy_svg before a picture's own cascade walk (`491ffd51`) | 1431 KB | 1372 KB | 1534 KB | 88 KB |
| fluffy_svg before its first-load work (`914eb92e`) | 1431 KB | 1365 KB | 1526 KB | 88 KB |
| fluffy_svg before matching element by element | 1559 KB | 1523 KB | 1692 KB | 88 KB |
| fluffy_svg before the SVG parser | 1751 KB | 1732 KB | 1985 KB | 88 KB |
| fluffy_svg before `StyleEngine.svg` | 1943 KB | 1910 KB | 2178 KB | 88 KB |
| flutter_svg 2.5.1 | 512 KB | 555 KB | 627 KB | 0 |
| jovial_svg 1.1.31 | 512 KB | 511 KB | 581 KB | 0 |

fluffy_svg adds between two and three times what the others do. Its Dart
code on Android is made of:

| Part | Size |
|---|---|
| fluffy_css | 421 KB: the cascade (115 KB), sheet and declaration parsing (99 KB), value parsing, `calc()` and colors (103 KB), selectors (59 KB), property grammar (35 KB) |
| fluffy_svg | 516 KB: drawing (363 KB, of it the renderer 103 KB, filters 89 KB and text layout 81 KB), paths and transforms (51 KB), the document and its caches (41 KB), widgets (26 KB), the XML parser (22 KB), fonts (13 KB) |
| fluffy_core | 36 KB: the arena and the atom table |
| The rest | 347 KB: object pools, names and stubs, and the parts of `dart:ui`, the SDK and Flutter the code above reaches |

The assets are the seven fragment shaders of the filter primitives, from
5 KB (arithmetic) to 21 KB (turbulence) each.

An app that only shows pictures leaves out what only HTML pages need.
`StyleEngine.svg` styles an SVG document as the page engine does, less
generated boxes, first letters, counters, line clamps, anchor fallbacks,
container queries, shadow parts and the pseudo-classes of form controls,
which with the shorthand table took 178 KB off. It also leaves out styling
on demand and the hints of old HTML attributes; its sheets are read by
`StyleSheetParser.svg`, which leaves out the shorthands and value forms
only box layout, scrolling and animation read (`margin`, `border`, `grid`,
`flex`, `animation`, ...), the at-rules a picture does not draw with
(`@keyframes`, `@font-face`, ...) and the definitions of those properties;
and it is styled by the rules of the page's default sheet that can reach
an SVG element. The document reads XML's character references rather than
HTML's table of 2231 names. With that, and the walks of `calc()`
expressions no longer inlined into one another, a further 266 KB came off.
Every element's computed style over the 1958 files of the comparison
corpus is the same but `overflow`, which the renderer reads from the
attribute, and every svg_compare case draws as before.

`StyleEngine.svg` then matches each element of a picture on its own rather
than once per chain of names, as a page is matched, which styles a picture
5 to 17% faster and leaves out the chain index, its signals and the stable
half of each rule set. It keeps no record of the `:has()` and sibling
answers that restyle a changed page, and finishes a style before the rules
only boxes read (borders, form controls, floats, blockification). A
document's shadow roots live in an object made when the first is attached.
Eleven calls of `any`, `every`, `fold` and `last` on lists the compiler
could not type made it keep those methods of every typed list; they loop
now. Identity maps and sets, which pulled in two more hash tables, are
plain ones, and the renderer reads the atoms of the names it draws with
from one object per atom table instead of 118 lazily interned fields.
That took 158 KB off; drawing, every computed value the renderer reads
and every svg_compare case are as before.

The work on first loads added 7 KB: the SVG user-agent sheet made in code
(3 KB, which keeps its text for documents over atoms of their own), the
plain values taken without the property definitions (1 KB) and the kept
answers of the search for `<use>` cycles; the APK is the same length.
Shaping text in its fill and drawing it with that paragraph (`1719405e`)
added 1.4 KB of Dart code on Android; `FluffySvg.warmUp()` is left out of
an app that does not call it, and one that does measured no larger.

A picture is then styled by a walk of its own (51 KB off; the APK is
64 KB shorter, `libapp.so` being padded): `StyleEngine.svg` files the
user-agent and author rules into one flat index and styles every element
once, in document order, with the values worked out by the code a page
uses, so a page's walk, its thirteen rule sets, its shared and sliced index
builds, its frontiers, the rules of generated boxes, the parent readers a
restyle owes and animation overrides are left out (23 KB). The pictures'
sheet cache parses a sheet again for another atom table rather than
copying it with its atoms renamed (13 KB). Smaller: media features held as
data rather than closures, a relative colour's `calc()` worked out by the
math functions' evaluator in place of a third parser, the colour matrices
as const tables scaled into a typed list rather than list literals of
twenty boxed numbers, CSS units looked up in a const table, and one table
of blend modes for `mix-blend-mode` and `feBlend`. Every computed value
and `<use>` copy style over the corpus and the resvg suite, and every
svg_compare case, are as before; the cascade of a group of badges is 5%
faster, of illustrations 6% and of Lumide icons 20%.

What remains is the cascade itself: CSS in `<style>` sheets, `style`
attributes and presentation attributes is parsed, matched and computed as
Chrome does it, where flutter_svg and jovial_svg handle a part of it, and
the filters, text layout and masks they draw in part or not at all.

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
tool/aot_bench/setup.sh                  # the Linux app of the release build timings, built in profile and release
tool/aot_bench/run.sh -r 5 -b gpu        # it under a headless sway (-b sw: software; -m release)
python3 -I tool/aot_bench/aggregate.py DIR   # medians and ranges of the runs in DIR
```

`tool/svg_compare.sh FILTER` scores only the cases whose name holds FILTER.
Each tool takes the machine-wide bench lock and runs in a memory-capped
scope (`tool/mem_cap.sh`). The files in `benchmarks/` are the outputs of the
run above: `report.txt` and `report.json` (accuracy, per area and per
case), `bench.json` and `bench.txt` (costs, frames, CPU and memory),
`icon_bench.txt` and `machine.txt`. The release build timings are in
`aot_gpu_profile.txt`, `aot_software_profile.txt`, `aot_gpu_release.txt`
and `aot_gpu_warm_up.txt` (the harness's own summaries) and `aot_sessions.txt` (the backend each
session reported).
