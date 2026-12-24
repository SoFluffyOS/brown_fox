# Benchmarks

brown_fox beside the other packages that do the same job.

| | Compared with | Results |
|---|---|---|
| **Markdown** | flutter_markdown_plus, turns | [markdown/RESULTS.md](markdown/RESULTS.md) |
| **HTML** | flutter_widget_from_html_core | [html/RESULTS.md](html/RESULTS.md) |
| **SVG** | flutter_svg, jovial_svg | [fluffy_svg's own page](../packages/fluffy_svg/BENCHMARKS.md), with its own tools |

## Ask for a package

Open a [benchmark request](https://github.com/SoFluffyOS/brown_fox/issues/new?template=benchmark_request.yml), or add it yourself as below. If you wrote a package here and we set it up badly, please tell us: we'll fix it and run everything again.

## Rules

1. **Published versions, release builds.** Every package comes from pub.dev, ours too, and each results page names the versions.
2. **Set up as its own documentation recommends.** If a package needs another one to do the job, both are named.
3. **The same documents for everyone**, with a picture of each to check that they drew the same content.
4. **Everything in a table is measured together.** Adding a package runs all of them again, one at a time, and a different one goes first each round.
5. **We show where we lose.**

## What the times are

Drawing times are the UI thread's work for one frame: build, layout and paint. The raster thread's work isn't in them. Pictures are taken out of the documents, since loading them would be timed too. Parsing times are the best of 15 runs after a warm-up.

Memory is what the whole app holds, beyond the same app with an empty page: Dart's heap and the engine's, where laid-out text lives. On macOS it is the number Activity Monitor shows.

## Run it

You need Flutter and Python 3 on macOS or Linux. Close what else is busy, plug in a laptop, then:

```sh
benchmarks/run.py markdown              # builds, runs three rounds, writes RESULTS.md
benchmarks/run.py markdown --rounds 1   # a quick look, which is not written
```

Add `--parts memory-chat` to measure one part again and keep the other numbers; the parts are in each suite's `suite.json`.

Each full run also saves its numbers, versions and machine in the suite's `results/`.

## Add a package

1. Add it to the suite's `pubspec.yaml`.
2. Copy a file in `lib/contestants/`, name it after the package, and fill in how it parses and draws.
3. Add it to `lib/contestants/contestants.dart`.
4. Try it with `--rounds 1`, and look at the pictures it saves.
5. Open a pull request. We run the full suite again on one machine before merging, so the numbers can be compared.

These apps aren't part of the pub workspace, so what they depend on never reaches our packages.
