# Conventions

How this repository is laid out, built, tested and written, for people and coding agents. `AGENTS.md` and `CLAUDE.md` are links to this file: edit it here.

## Project Overview

brown_fox is a pure-Dart, data-oriented HTML + CSS + JS engine with no WebView. Its first product is a live preview inside Lumide (`lumide_html_preview`). It is a Dart workspace monorepo; `fluffy_core`, `fluffy_html`, `fluffy_markdown`, `fluffy_css`, `fluffy_js` and the optional API packages (`fluffy_net`, `fluffy_storage`, `fluffy_workers`, `fluffy_page_extras`) are pure Dart, `fluffy_svg`, `fluffy_render`, `lumide_html_preview` and `lumide_html_preview_turbo` use Flutter. The preview loads pages on the main isolate by default (`PageLoader`); the heavier loading machinery lives in `lumide_html_preview_turbo` and is plugged in by the host.

Planning docs live in `_internal_docs/` (plan, roadmap, blueprint). That folder is git-ignored and never committed.

## Common Commands

```bash
dart pub get                                   # from the repo root (workspace)
dart analyze                                   # whole workspace
dart fix --apply && dart format .
tool/test.sh fluffy_js                           # one package, memory-capped, --concurrency=2
tool/mem_cap.sh flutter test tool/x_test.dart    # any other run over page content, memory-capped
cd packages/fluffy_core && dart test           # one pure-Dart package
cd packages/fluffy_render && flutter test      # Flutter packages
cd packages/fluffy_html && dart test test/parse_benchmark_test.dart   # milestone benchmarks
cd packages/fluffy_markdown && ../../tool/mem_cap.sh dart run tool/spec_report.dart [fixture] [example ...]   # CommonMark (default) or gfm-extensions.json examples, each failure shown
cd packages/fluffy_js && tool/dom_sweep.sh [--failures] [--update] [--no-extensions]  # DOM conformance sweep against Chrome's answers (every optional API package installed unless --no-extensions)
cd packages/fluffy_js && tool/dom_sweep_chrome.sh   # re-record Chrome's answers (holds the bench lock shared, as a suite)
packages/lumide_html_preview/tool/compare.sh SITE_DIR [W] [H]   # one page against Chrome's screenshot (holds the bench lock)
packages/fluffy_svg/tool/svg_compare.sh [--update] [FILTER]   # fluffy_svg, flutter_svg and jovial_svg against Chrome over the resvg suite, badges and Lumide icons (holds the bench lock)
packages/fluffy_svg/tool/svg_fuzz.sh [SEED] [COUNT]   # draws COUNT random mutations of the SVG corpus one after another in one process and reports the ones that throw or are slow, and the one a run stopped in (memory-capped, time-bounded, not part of the suite)
benchmarks/run.py markdown|html [--rounds 1]   # our published packages against others, writes the suite's RESULTS.md (holds the bench lock); how to add one is in benchmarks/README.md
packages/lumide_html_preview/tool/line_probe.sh [--chrome] [--scale=2] [page ...]   # line and box geometry of the probe pages against Chrome's, value by value (--chrome re-records Chrome, --scale=2 at device scale 2)
packages/lumide_html_preview/tool/geometry.sh [--chrome] SITE_DIR...   # every element's border box against Chrome's, layout apart from text rasterization (holds the bench lock)
packages/lumide_html_preview/tool/stall_probe.sh SITE_DIR...   # the longest stretch loading each saved page with the default loader holds the main isolate, and the stage it fell in (holds the bench lock)
cd packages/lumide_html_preview && ../../tool/mem_cap.sh flutter test tool/record_fonts_test.dart   # re-record the fonts the compare tools draw in, after this machine's fonts change
```

The DOM conformance sweep (`packages/fluffy_js/conformance/dom_sweep/`) runs 563 checks of DOM, event, form, CSSOM, observer and geometry APIs (561 counted; Chrome times out on 2) on a fresh fixture in the engine, each under the runtime's fuel budget and a fake-clock and wall-time limit, and compares every answer with headless Chrome's (`chrome.json`). `expected_pass.txt` lists the checks that pass and `test/dom_sweep_test.dart` fails when one of them stops passing; after a fix, record the new passes with `--update` and commit `expected_pass.txt` and `summary.json` with it. Checks named `layout.*` read geometry, which the headless page lacks: `packages/lumide_html_preview/test/dom_sweep_layout_test.dart` runs them in a page that lays out and records them with `SWEEP_UPDATE=1`. Chrome answers the checks named `layout.frames.*` and `frames.*`, which wait for frames (timelines, resize and intersection observers, view transitions) that `--dump-dom` never draws, in a headless Chrome that draws them (`tool/dom_sweep_frames.py`).

Fonts are picked as Chrome picks them on the platform (`FontCatalog`, `FontResolver.usePlatformFonts`): on Linux a family name, a generic family and a character no font of the text has go through fontconfig (`SystemFonts`, read once per process), and the faces are loaded into the text engine when a page first needs them. The compare tools use the same resolver over a recording of this machine's fontconfig answers (`tool/fonts/fontconfig.txt.gz`).

Lines are stacked as Chrome stacks them (`LineGeometry`, `InlineMetrics`): the text engine only breaks and shapes them, and a run's paragraph is a `LaidParagraph` that moves every vertical answer to where its line stands and draws each line on its own baseline; draw it with `paintParagraph`, never `Canvas.drawParagraph`. The probe pages in `packages/lumide_html_preview/tool/line_probe/` check this against Chrome.

## Architecture

| Package | Depends on | Responsibility |
|---|---|---|
| `fluffy_core` | nothing | `DocumentArena` (structure of arrays), `AtomTable`, `FenwickTree`, dirty flags, entity decoding, `SourceText` |
| `fluffy_html` | core | single-pass tokenizer and tree builder writing spans into the arena |
| `fluffy_markdown` | core, html | optional: CommonMark 0.31.2 and GitHub Flavored Markdown built straight into the arena as the elements cmark-gfm's HTML makes, text as spans of the Markdown, raw HTML through the tree builder in place |
| `fluffy_css` | core | tokenizer, selectors, ancestor Bloom filter cascade, flyweight `StylePool`, user-agent sheet |
| `fluffy_js` | core, html | Pratt parser, bytecode compiler, fuel-budgeted VM, DOM handle bridge |
| `fluffy_net` | js | optional `NetExtension`: `WebSocket`, `EventSource`, the cookies behind `document.cookie` |
| `fluffy_storage` | js | optional `StorageExtension`: IndexedDB, the Cache API |
| `fluffy_workers` | js | optional `WorkersExtension`: `Worker`, `MessageChannel`/`MessagePort`, `BroadcastChannel` |
| `fluffy_page_extras` | core, js | optional `PageExtrasExtension`: fullscreen, view transitions, `navigator.clipboard`, compression streams |
| `fluffy_svg` | core, css | standalone SVG: XML parser into the arena, cascade, renderer, picture cache, `FluffySvg` widget |
| `fluffy_render` | core, html, css, svg | block, inline and flex layout, paragraph LRU, `RenderHtmlViewport`, hit-testing |
| `fluffy_html_view` | html, render, svg | `FluffyHtml`, the public widget: loads a page's pictures and re-exports the little of `fluffy_render` an app needs. No scripts |
| `lumide_html_preview` | all | Lumide built-in plugin: split pane, unsaved-buffer linker, inspector, console sink |
| `lumide_html_preview_turbo` | preview, engine | optional `TurboPageLoader` a host passes to `PreviewSession(loader:)`: parse and compile workers, streamed pages, sheet parse-ahead, resource hints, load traces, back/forward cache |

Web APIs only a full browser needs live in the optional packages as `ScriptExtension`s. A host imports and passes the ones it wants (`ScriptRuntime(extensions:)`, `PreviewSession(extensions:)`); a left-out group is absent, as in a browser without it, never a stub, and is never compiled. What they need from the host (socket connector, cookie jar, clipboard, leaving fullscreen) is `fluffy_js`'s `HostServices`, which `PreviewSession` fills and each extension reads from its `ScriptRealm`, so no package above names an extension type. `fluffy_js` and `lumide_html_preview` list them only as dev dependencies, for the sweeps and the comparison tools (`tool/all_extensions.dart`).

Dependencies point one way, down the table. `fluffy_core` has zero dependencies and never imports Flutter.

### Data-oriented rules

- A node is an `int` index into `DocumentArena` lanes. Never allocate a heap object per DOM node, layout box or style.
- Text and attribute values are `(bufferId, start, length)` spans into a `SourceText`. Copy a string only when script mutates it.
- Names are atoms. Compare tags, classes, ids and property names as integers, never as strings, in hot paths.
- Raise the narrowest dirty flag: paint-only changes must not trigger layout, style changes must not rebuild unrelated subtrees.
- Native resources (`ui.Paragraph`) live in a bounded LRU and are disposed on eviction.
- Parsed nodes are in pre-order (`subtreeSize` is exact while `arena.isLinear`). Script edits link through the child and sibling lanes; code that must stay correct after edits follows those links.

## Code Conventions

**Imports**: always `package:` imports, never relative. Import the barrel, not individual files.

**Barrel exports**: each folder with multiple files has a barrel named after the folder (`parser/parser.dart`). Each package has one public library file at `lib/<package>.dart`.

**Null safety**: never use `!`. Use pattern matching (`if (x case final v?)`) or local promotion with an early return.

**Early returns**: prefer guard clauses over `else`. Keep the main flow flat.

**Switch over ternary**: use `switch` expressions instead of `? :`.

**Dart 3 features**: use records, patterns, sealed types and collection `if`/`for`. Name pattern variables descriptively.

**Logging**: no `print()` in `lib/`. Report through return values, callbacks or a sink the host provides.

**Comments**: explain why, not how. No TODO or placeholder comments. Name boolean conditions with variables instead of commenting them.

**Doc comments**: `///` on public API, short and without buzzwords.

**File size**: small, focused files, one type per responsibility. Split anything that grows large.

**Linting**: `always_use_package_imports`, `prefer_single_quotes`, `prefer_const_constructors`, `prefer_const_declarations`, `unawaited_futures`, `avoid_print`. Trailing commas preserved. `dart analyze` must be clean.

**Dispose**: dispose every controller, listener, subscription and native handle in `dispose()`.

**Flutter packages**: import `flutter/widgets.dart` or `flutter/rendering.dart`, never `flutter/material.dart`. In Lumide-facing UI, use its design tokens (`Spacing.dX`) instead of magic numbers.

**Processes**: inside Lumide, start processes through its `ProcessLauncher`, never `Process.start`.

## Performance Constraints

These are milestones with tests, not aspirations. A change that breaks one is a regression.

| Milestone | Budget |
|---|---|
| Parse 10,000 nodes | under 4 ms, zero arena growth |
| Resolve styles for 10,000 nodes | under 3 ms, 95%+ descendant rejections by Bloom mask |
| Script click to repaint | under 1 ms |
| Paragraph pool | at most 256 live `ui.Paragraph` objects |
| Longest main-isolate block loading nodejs.org's front page (default loader, 8 ms style and script slices) | under 250 ms, best of 4 warm loads |

Run expensive work (parse, cascade, layout) synchronously only within a frame budget; script runs under an opcode fuel budget per tick so an infinite loop cannot freeze the UI.

## Testing

- Every feature ships with tests in the package's `test/`. Fix a bug with a test that fails first.
- Benchmarks that guard a milestone are tests with a generous but real threshold, warmed up, best of several runs.
- Prefer tests on real behavior (parse, cascade, run, lay out) over mocks.
- Run suites one package at a time with `tool/test.sh [package]`: each run is memory-capped (`TEST_MEMORY_MAX`, default 6G), uses `--concurrency=2` and a timeout, and waits for one of two machine-wide test slots (`TEST_SLOTS`). Never run several packages' suites in parallel. Each package's `dart_test.yaml` sets the same concurrency and a per-test timeout.
- Benches and suites never overlap. `tool/bench_lock.sh` keeps one machine-wide lock, `${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock` (beside the `brownfox-test-slots` directory): `compare.sh` and the other benches hold it exclusively, and the test runner holds it shared around each suite, so a suite waits while a bench runs and a bench waits for the suites already running (and stops new ones from starting). Time things only through those tools; a timing you run by hand belongs under `flock -o ${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock <command>`. An older outer `flock` around a bench still works beside it.
- Every tool that runs page content is memory-capped, not only the test runners: `compare.sh`, `line_probe.sh`, `dom_sweep.sh` and `dom_sweep_chrome.sh` start their Dart VM or `flutter_tester` through `tool/mem_cap.sh` (`systemd-run --user --scope -p MemoryMax=$BENCH_MEMORY_MAX -p MemorySwapMax=0`, default 6G, beside `TEST_MEMORY_MAX`; the test runners use `TEST_MEMORY_MAX` through the same helper). When the cap kills something the run prints `!! killed by the memory cap at 6G` and exits 137: do not retry it blindly, find what grew. Without a user systemd it falls back to `ulimit -v` with a warning, never to uncapped. Never run `flutter_tester`, `dart run` on page content or `flutter test` outside a capped wrapper: an ad-hoc tool test or script is `tool/mem_cap.sh flutter test tool/x_test.dart` (a 28 GB `flutter_tester` from an uncapped `compare.sh` once triggered a global out-of-memory kill).
- A script test must be bounded: every loop in test JavaScript terminates on its own, and a test that raises the harness fuel raises it only as far as the work needs. A runaway loop that also grows an array is how a test reached 20 GB and was killed by the kernel.

## Commits

- Conventional commits: `feat(html): ...`, `fix(css): ...`, `refactor(core): ...`, `test(js): ...`, `docs: ...`, `chore: ...`.
- One focused commit per completed task or logical change. Never bundle unrelated work. Leave unrelated working-tree edits out.
- Commit and push after each completed task.
- Do not add co-author trailers or mention the assistant in commit messages.

## Checklist Before Commit

- `dart analyze` is clean and `dart fix --apply && dart format .` is applied
- No `!` operator, no `? :`, no needless `else`
- `const` constructors where possible
- Package imports and barrel exports only
- Tests added for new behavior, milestone benchmarks still pass
- `fluffy_core` still has zero dependencies
- Docs only where helpful, impactful or breaking
- The commit holds one logical change

## Lumide Integration

- brown_fox is a git submodule of the Lumide repo; the integration work lives on a separate Lumide branch, rebased on `origin` regularly.
- Lumide's own rules (see its `CLAUDE.md`) apply to code that lands there: `Spacing.dX` tokens, `context.select` in frames, `ProcessLauncher`, `printLog`, barrels.
- `lumide_flutter`, `lumide_api` and the other Lumide submodules are not edited from here.
