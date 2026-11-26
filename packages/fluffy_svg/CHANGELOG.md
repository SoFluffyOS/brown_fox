## 0.1.0

First release. Parses standalone SVG files and the `<svg>` of a page, styles
them with the CSS cascade of `fluffy_css` and draws them as Chrome does, with
a `FluffySvg` widget (asset, file, network, memory and string constructors),
a raster cache for icons and fragment shaders for the pixel-by-pixel filters.
Not drawn yet: SMIL animation. Accuracy against headless Chrome is in
`BENCHMARKS.md`.
