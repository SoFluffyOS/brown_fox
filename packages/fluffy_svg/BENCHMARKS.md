# fluffy_svg benchmarks

How closely fluffy_svg draws SVG as Chrome does, and what drawing costs,
measured against two other Flutter SVG renderers on the same files at the
same sizes. Every number below comes from one run on commit `693008f5`
(5 November 2026); the raw results are in [`benchmarks/`](benchmarks/).

## What was compared

| | Version |
|---|---|
| fluffy_svg | this repository, commit `693008f5` |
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
| badges | 14 | 1.42% (4) | 84.21% (0) | 46.22% (0) |
| icons | 101 | 0.00% (101) | 0.45% (100) | 0.00% (101) |
| illustrations | 8 | 0.00% (8) | 0.35% (7) | 12.50% (7) |
| images | 37 | 0.69% (36) | 28.89% (2) | 21.41% (3) |
| images-document | 6 | 2.95% (5) | 50.22% (0) | 50.22% (0) |
| resvg/filters | 413 | 12.81% (281) | 27.29% (111) | 27.40% (122) |
| resvg/masking | 94 | 2.24% (83) | 20.36% (41) | 12.93% (59) |
| resvg/paint-servers | 158 | 0.07% (157) | 22.42% (83) | 16.63% (92) |
| resvg/painting | 310 | 0.49% (284) | 12.25% (162) | 12.43% (146) |
| resvg/shapes | 133 | 1.06% (120) | 23.19% (88) | 6.12% (109) |
| resvg/structure | 267 | 1.80% (252) | 22.13% (107) | 17.84% (131) |
| resvg/text | 387 | 1.72% (228) | 19.96% (11) | 14.05% (4) |
| **all** | 1928 | 3.64% (1559) | 20.66% (712) | 16.53% (774) |

The main gaps of fluffy_svg are filters: lighting, turbulence, morphology,
convolution and displacement primitives are not drawn yet (they pass their
input through), which is most of the 12.8% of resvg/filters.

### Per case

flutter_svg drew every badge blank in this setup (a single colour, the
background), which is where its scores near 90% come from; jovial_svg drew
parts of their shapes and none of their text. Two image cases are pictures Chrome cannot
show and draws as its broken-image icon, which fluffy_svg does not draw:
`svgz` (a gzipped SVG in a `data:` URL) and `external_missing` (a file that
is not there).

#### badges

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| badgen_npm | 0.14% | 41.46% | 41.01% |
| build_passing | 1.97% | 91.26% | 51.63% |
| coverage | 1.86% | 92.20% | 51.15% |
| discord | 1.77% | 92.76% | 49.42% |
| downloads | 1.34% | 91.62% | 51.83% |
| flat_square | 0.98% | 90.95% | 45.95% |
| for_the_badge | 0.88% | 94.02% | 22.91% |
| github_actions | 0.72% | 37.57% | 33.96% |
| license_mit | 1.84% | 91.81% | 52.20% |
| logo_github | 2.31% | 90.08% | 45.52% |
| npm_version | 1.21% | 93.39% | 50.38% |
| plastic | 2.08% | 90.45% | 57.38% |
| pub_version | 1.46% | 92.98% | 48.80% |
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
| svgz | 25.59% | 25.59% | 25.59% |
| through_use | 0.00% | 29.57% | 1.90% |
| transformed | 0.00% | 2.10% | 2.10% |
| webp | 0.00% | 3.64% | 3.64% |
| width_only | 0.00% | 18.00% | 18.00% |

#### images-document

| Case | fluffy_svg | flutter_svg | jovial_svg |
|---|---:|---:|---:|
| external_fe_image | 0.00% | 48.00% | 48.00% |
| external_jpeg | 0.00% | 60.72% | 60.72% |
| external_missing | 17.70% | 17.70% | 17.70% |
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
- First draw: recording a freshly parsed picture into a `Picture`, then
  rasterizing that at the device size (`Picture.toImage`).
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

| Renderer | Parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once |
|---|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 227 | 49 | 46 | 3 | 37 |  |
| fluffy_svg raster cache | 227 | 49 | 46 | 7 | 32 | 143 |
| flutter_svg | 156 | 3 | 41 | 2 | 28 |  |
| jovial_svg | 147 | 11 | 41 | 5 | 28 |  |

#### Badges (14 files)

| Renderer | Parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once |
|---|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 424 | 620 | 137 | 5 | 132 |  |
| fluffy_svg raster cache | 424 | 620 | 137 | 7 | 41 | 780 |
| flutter_svg | 512 | 4 | 139 | 3 | 119 |  |
| jovial_svg | 388 | 131 | 120 | 112 | 123 |  |

#### Illustrations (8 files)

| Renderer | Parse | First draw: record | First draw: raster | Warm draw: record | Warm draw: raster | Rasterize once |
|---|---:|---:|---:|---:|---:|---:|
| fluffy_svg vector | 1415 | 2185 | 1117 | 22 | 1116 |  |
| fluffy_svg raster cache | 1415 | 2185 | 1117 | 22 | 1116 | 219 |
| flutter_svg | 4914 | 25 | 1154 | 24 | 1080 |  |
| jovial_svg | 473 | 45 | 567 | 39 | 575 |  |

### Frames

`tool/svg_bench.sh frames`. Two scrolled views, as widgets, at device pixel
ratio 2: a 400 by 600 grid of 200 icons at 24 pixels (`FluffySvg.string`,
`SvgPicture.string`, `ScalableImageWidget`, and the same grid as font
glyphs for reference), and a 600 by 600 list of 60 rows each holding an icon
at 32 pixels, a badge 120 wide and an illustration 128 wide. After 30
warm-up frames, 300 frames each scroll by 13.7 pixels. UI time is the
frame's build, layout and paint recording (`tester.pump`); raster time is
the frame's layers rasterized at the device size
(`RenderRepaintBoundary.toImage`).

#### 200 icons

| Renderer | UI median | UI p90 | UI p99 | UI max | Raster median | Raster p90 | Raster p99 | Raster max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 1.26 | 2.05 | 2.65 | 3.33 | 3.66 | 3.77 | 3.96 | 4.29 |
| fluffy_svg vector | 1.19 | 1.95 | 2.14 | 2.31 | 3.77 | 3.95 | 4.09 | 4.15 |
| flutter_svg | 1.21 | 1.99 | 2.20 | 4.34 | 3.65 | 3.81 | 3.95 | 4.48 |
| jovial_svg | 1.16 | 2.00 | 2.19 | 2.61 | 3.77 | 3.95 | 4.23 | 4.41 |
| IconData glyphs | 1.15 | 1.96 | 2.12 | 2.21 | 1.63 | 1.75 | 1.91 | 3.97 |

#### Mixed page

| Renderer | UI median | UI p90 | UI p99 | UI max | Raster median | Raster p90 | Raster p99 | Raster max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 0.39 | 1.48 | 8.47 | 10.53 | 3.60 | 3.82 | 3.98 | 4.01 |
| fluffy_svg vector | 0.35 | 1.41 | 5.52 | 7.10 | 5.74 | 8.18 | 8.74 | 9.09 |
| flutter_svg | 0.35 | 1.32 | 2.03 | 2.29 | 12.81 | 14.83 | 16.04 | 16.38 |
| jovial_svg | 0.27 | 0.68 | 1.69 | 2.63 | 5.65 | 8.01 | 8.41 | 8.61 |

In the mixed page the raster cache takes more UI time on the frames that
bring new pictures into view (p99 8.5 ms, against 2.0 for flutter_svg),
where each new picture is rasterized once at its size, and less raster
time on every frame than the vector renderers: a bitmap per picture
instead of its paths. fluffy_svg as vectors has the same kind of slower
frames, recording each new picture once into its picture cache.

The older `tool/icon_bench.sh` times a frame of the same 200 icons drawn
straight onto a canvas (recording plus rasterizing):

```
BENCH flutter_svg          frame 5.175 ms (recording 0.231 ms)
BENCH IconData glyphs      frame 1.484 ms (recording 0.031 ms)
BENCH fluffy_svg vector    frame 5.281 ms (recording 0.241 ms)
BENCH fluffy_svg raster    frame 2.226 ms (recording 0.081 ms)
BENCH fluffy_svg atlas     frame 2.807 ms (recording 0.018 ms)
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
| fluffy_svg raster cache | 3060 | 2981 | 103 | 456 | 367 | 2660 | 133 | 1434 |
| fluffy_svg vector | 3050 | 3006 | 101 | 470 | 376 | 2668 | 125 | 0 |
| flutter_svg | 2980 | 2924 | 102 | 455 | 363 | 2655 | 126 | 0 |
| jovial_svg | 3050 | 2991 | 102 | 456 | 362 | 2654 | 116 | 0 |

#### Mixed page

| Renderer | CPU time (ms) | Wall (ms) | CPU % | RSS before (MB) | RSS after (MB) | Max RSS (MB) | Dart heap (MB) | Raster cache (KiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fluffy_svg raster cache | 2590 | 2525 | 103 | 521 | 385 | 3841 | 145 | 9814 |
| fluffy_svg vector | 3940 | 3873 | 102 | 518 | 387 | 3842 | 133 | 0 |
| flutter_svg | 7570 | 7501 | 101 | 546 | 394 | 3849 | 136 | 0 |
| jovial_svg | 3710 | 3680 | 101 | 540 | 385 | 3841 | 112 | 0 |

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
