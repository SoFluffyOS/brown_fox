# Third-party files

Work by other people in this repository, where it came from and its license. The first table is in the packages themselves, with each notice in the package's `LICENSE`. The rest is test material: it is in the repository, and in none of the packages.

Names and logos are trademarks of their owners.

## In the packages

| Files | From | License |
|---|---|---|
| `packages/fluffy_svg/shaders/` | [Skia](https://skia.org), ported to Flutter shaders | BSD-3-Clause |
| `packages/fluffy_markdown/lib/src/emit/markdown_alert.dart` | The alert icons of [Octicons](https://github.com/primer/octicons), GitHub | MIT |
| `packages/fluffy_render/lib/src/paint/broken_image_icon.dart` | The broken-image icon of [Chromium](https://www.chromium.org) | BSD-3-Clause |
| `unicode_script_data.dart`, `bidi_class_data.dart` and `emoji_presentation.dart` in `packages/fluffy_render/lib/src/text/` | The [Unicode Character Database](https://www.unicode.org/ucd/) | Unicode License v3 |
| `string_case_data.dart` and `unicode_normalization_data.dart` in `packages/fluffy_js/lib/src/builtins/`, and the date and plural rules in `packages/fluffy_js/lib/src/intl/` | The Unicode Character Database and [CLDR](https://cldr.unicode.org) | Unicode License v3 |
| `packages/fluffy_pdf/assets/fonts/` | The substitute fonts of [PDFium](https://pdfium.googlesource.com/pdfium/) | BSD-3-Clause |
| `packages/fluffy_pdf/assets/cmaps/` | The [CMap resources](https://github.com/adobe-type-tools/cmap-resources) of Adobe | BSD-3-Clause |
| `packages/fluffy_pdf/lib/src/graphics/cmyk_data.dart` | Colors drawn by [PDFium](https://pdfium.googlesource.com/pdfium/) | BSD-3-Clause |
| The area coverage in `packages/fluffy_pdf/lib/src/raster/` | [font-rs](https://github.com/raphlinus/font-rs) | Apache-2.0 |
| Three tables in `packages/fluffy_pdf/lib/src/fonts/glyph_order_data.dart` | [pdf.js](https://github.com/mozilla/pdf.js) | Apache-2.0 |
| `packages/fluffy_pdf/lib/src/fonts/font_data.dart` | The [Adobe Glyph List](https://github.com/adobe-type-tools/agl-aglfn) and metrics from [hayro](https://github.com/LaurenzV/hayro) | BSD-3-Clause and Apache-2.0 |

## SVG files

In `packages/fluffy_svg/tool/corpus/`. Each folder's `SOURCES.txt` has the address of every file.

| Files | From | License |
|---|---|---|
| `illustrations/flag_*` | Wikimedia Commons | Public domain |
| `illustrations/twemoji_*` | [Twemoji](https://github.com/jdecked/twemoji), copyright 2019 Twitter, Inc and other contributors | CC BY 4.0 |
| `exports/fa_*` | [Font Awesome Free](https://github.com/FortAwesome/Font-Awesome) | CC BY 4.0 |
| `exports/bi_*` | [Bootstrap Icons](https://github.com/twbs/icons) | MIT |
| `exports/tabler_*` | [Tabler Icons](https://github.com/tabler/tabler-icons) | MIT |
| `exports/lucide_*` | [Lucide](https://github.com/lucide-icons/lucide) | ISC |
| `exports/si_*` | [Simple Icons](https://github.com/simple-icons/simple-icons) | CC0 1.0 |
| `exports/fluent_*` | [Fluent Emoji](https://github.com/microsoft/fluentui-emoji) | MIT |
| `exports/tango_*` | [Tango icons](https://github.com/Distrotech/tango-icon-theme) | Public domain |
| `exports/ai_topcoat_*` | [Topcoat icons](https://github.com/topcoat/icons) | Apache-2.0 |
| `exports/mpl_*` | [matplotlib](https://github.com/matplotlib/matplotlib) | Matplotlib License |
| `exports/k8s_components.svg` | [Kubernetes documentation](https://github.com/kubernetes/website) | CC BY 4.0 |
| `badges/` | [Shields](https://github.com/badges/shields), GitHub and [Badgen](https://badgen.net) | Shields is Apache-2.0; the others state none for a badge |
| `lumide_icons/material/` | [Material Design Icons](https://pictogrammers.com/library/mdi/) | Apache-2.0, in the folder's `LICENSE` |
| `lumide_icons/*.svg` | Lumide | SoFluffy's own |

## PDF

| Files | From | License |
|---|---|---|
| `packages/fluffy_pdf/test/fixtures/jbig2/` | The JBIG2 tests of [SerenityOS](https://github.com/SerenityOS/serenity) | BSD-2-Clause |
| `packages/fluffy_pdf/test/fixtures/files/` | The test files of [pdf.js](https://github.com/mozilla/pdf.js) | Apache-2.0 |

## Markdown

| Files | From | License |
|---|---|---|
| `packages/fluffy_markdown/test/fixtures/commonmark-0.31.2.json` | [CommonMark specification](https://github.com/commonmark/commonmark-spec), John MacFarlane | CC BY-SA 4.0 |
| `packages/fluffy_markdown/test/fixtures/gfm-*.json` | [cmark-gfm](https://github.com/github/cmark-gfm) specification and tests | CC BY-SA 4.0 |

`packages/fluffy_markdown/test/corpus/` has the READMEs of these projects as they were on 5 November 2026, and the HTML cmark-gfm makes of them. `sources.tsv` has the exact versions. The license is the project's own, as GitHub reports it.

| Project | License |
|---|---|
| [ansible/ansible](https://github.com/ansible/ansible) | GPL-3.0 |
| [BurntSushi/ripgrep](https://github.com/BurntSushi/ripgrep) | Unlicense |
| [dart-lang/sdk](https://github.com/dart-lang/sdk) | BSD-3-Clause |
| [denoland/deno](https://github.com/denoland/deno) | MIT |
| [EbookFoundation/free-programming-books](https://github.com/EbookFoundation/free-programming-books) | CC-BY-4.0 |
| [electron/electron](https://github.com/electron/electron) | MIT |
| [facebook/react](https://github.com/facebook/react) | MIT |
| [flutter/flutter](https://github.com/flutter/flutter) | BSD-3-Clause |
| [freeCodeCamp/freeCodeCamp](https://github.com/freeCodeCamp/freeCodeCamp) | BSD-3-Clause |
| [ggerganov/llama.cpp](https://github.com/ggerganov/llama.cpp) | MIT |
| [golang/go](https://github.com/golang/go) | BSD-3-Clause |
| [junegunn/fzf](https://github.com/junegunn/fzf) | MIT |
| [jwasham/coding-interview-university](https://github.com/jwasham/coding-interview-university) | CC-BY-SA-4.0 |
| [kubernetes/kubernetes](https://github.com/kubernetes/kubernetes) | Apache-2.0 |
| [mermaid-js/mermaid](https://github.com/mermaid-js/mermaid) | MIT |
| [microsoft/PowerToys](https://github.com/microsoft/PowerToys) | MIT |
| [microsoft/TypeScript](https://github.com/microsoft/TypeScript) | Apache-2.0 |
| [microsoft/vscode](https://github.com/microsoft/vscode) | MIT |
| [neovim/neovim](https://github.com/neovim/neovim) | Apache-2.0 and the Vim license |
| [nodejs/node](https://github.com/nodejs/node) | MIT, with notices for bundled code |
| [ohmyzsh/ohmyzsh](https://github.com/ohmyzsh/ohmyzsh) | MIT |
| [public-apis/public-apis](https://github.com/public-apis/public-apis) | MIT |
| [pytorch/pytorch](https://github.com/pytorch/pytorch) | BSD-style |
| [rails/rails](https://github.com/rails/rails) | MIT |
| [rust-lang/rust](https://github.com/rust-lang/rust) | MIT or Apache-2.0 |
| [sindresorhus/awesome](https://github.com/sindresorhus/awesome) | CC0-1.0 |
| [tailwindlabs/tailwindcss](https://github.com/tailwindlabs/tailwindcss) | MIT |
| [tensorflow/tensorflow](https://github.com/tensorflow/tensorflow) | Apache-2.0 |
| [twbs/bootstrap](https://github.com/twbs/bootstrap) | MIT |
| [vercel/next.js](https://github.com/vercel/next.js) | MIT |
| [vuejs/core](https://github.com/vuejs/core) | MIT |
| [yt-dlp/yt-dlp](https://github.com/yt-dlp/yt-dlp) | Unlicense |

## Pages and fonts

In `packages/lumide_html_preview/test/fixtures/`.

| Files | From | License |
|---|---|---|
| `nodejs_page.json.gz` | The front page of [nodejs.org](https://github.com/nodejs/nodejs.org) with its scripts and styles | MIT, OpenJS Foundation and contributors; the bundled scripts keep their own |
| `inter-cyrillic.woff2` | [Inter](https://github.com/rsms/inter) | SIL Open Font License 1.1 |
| `jetbrains-mono-cyrillic.woff2` | [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) | SIL Open Font License 1.1 |

Something missing or wrong? Please open an [issue](https://github.com/SoFluffyOS/brown_fox/issues).
