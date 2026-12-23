# Contributing

Thanks for helping. A small file that shows a problem is already a big part of the fix.

## Report a problem

Open an [issue](https://github.com/SoFluffyOS/brown_fox/issues/new/choose) and pick a form. If something is drawn wrong, attach the smallest SVG, HTML or Markdown that shows it.

## Set up

You need Flutter 3.38 or later. The repository is one pub workspace, so a single command gets every package:

```sh
git clone https://github.com/SoFluffyOS/brown_fox.git
cd brown_fox
flutter pub get
```

## Make a change

1. For anything large, open an issue first, so no work is wasted.
2. Add a test that fails without your change.
3. Run the package's tests, the analyzer and the formatter:

   ```sh
   cd packages/fluffy_svg
   flutter test --concurrency=2
   dart analyze
   dart format .
   ```

4. Add a line to the package's `CHANGELOG.md` under `## Unreleased` if people using it will notice.
5. Open a pull request with one change in it.

A few tests compare text drawing or measure speed, and can fail on one machine and pass on another. If a test also fails without your change, say so in the pull request.

## Conventions

- Commits: `fix(svg): keep the dash offset of a rounded rect`. The word in brackets is the package or the part.
- No `!` operator and no `print()` in `lib/`. Guard clauses over `else`.
- Imports are always `package:` imports.
- `fluffy_core` has no dependencies, and the pure Dart packages never import Flutter.
- Drawing follows what Chrome does. When a specification and Chrome disagree, say which one you followed.

[CONVENTIONS.md](CONVENTIONS.md) has the full list, the architecture and the comparison tools.
