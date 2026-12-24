# Markdown benchmarks

<!-- Written by benchmarks/run.py from results/2026-12-24.json. -->

Run on 2026-12-24: Apple M2 Pro, macOS 26.6.1, Flutter 3.50.4, release build. Each number is the middle one of 3 rounds. Bold is the best, and anything within 5% of it.

| | Versions | |
|---|---|---|
| **fluffy_markdown** | fluffy_markdown 0.1.0, fluffy_html_view 0.1.0 | Drawn by `fluffy_html_view`. |
| **flutter_markdown_plus** | flutter_markdown_plus 1.1.0, markdown 7.4.0 | Parses with `package:markdown`, which the parsing and accuracy rows measure directly. |
| **turns** | turns 0.1.1+2, flutter_markdown_plus 1.1.0 | Has a parser but doesn't draw Markdown: `flutter_markdown_plus` draws each of its segments, and the widget of a finished one is kept, as its documentation suggests. |

## Parsing

Milliseconds to parse the text, without drawing it. Less is better.

| | fluffy_markdown | flutter_markdown_plus | turns |
|---|---:|---:|---:|
| Chat message, 1 KB | **0.038** | 0.28 | 0.3 |
| README, 22 KB | **0.34** | 5.5 | 6.2 |
| Long document, 200 KB | **3.6** | 59 | 64 |
| Each word of a 24 KB reply | **0.019** | 3.5 | 0.047 |

## Showing a document

Milliseconds of the frame that first shows it. Less is better.

| | fluffy_markdown | flutter_markdown_plus | turns |
|---|---:|---:|---:|
| Chat message, 1 KB | **2.8** | **2.8** | 2.9 |
| README, 5 KB | **4.5** | 4.7 | 4.7 |
| README, 21 KB | 23 | **21** | 23 |
| Long reply, 24 KB | 27 | **26** | 27 |

## Drawing a reply as it streams in

Milliseconds of the frame after each new word. Less is better.

| | fluffy_markdown | flutter_markdown_plus | turns |
|---|---:|---:|---:|
| 7 KB reply | 0.48 | 2.8 | **0.32** |
| 7 KB reply, slowest 1% of words | 0.92 | 5.6 | **0.72** |
| 24 KB reply | 1.1 | 10 | **0.67** |
| 24 KB reply, slowest 1% of words | 2.3 | 24 | **1.4** |

## Changing the width

Milliseconds of the frame after the page gets narrower, with the same widget, as when a window is resized. Less is better.

| | fluffy_markdown | flutter_markdown_plus | turns |
|---|---:|---:|---:|
| Chat message, 1 KB | 2.7 | **0.35** | **0.34** |
| README, 5 KB | 4.4 | **0.44** | **0.44** |
| README, 21 KB | 22 | **1.8** | **1.8** |
| Long reply, 24 KB | 27 | **2.8** | **2.7** |

Why fluffy_html_view is slower here: it lets go of its laid-out text once a page is drawn, and of the whole document when the page is small, so a page at rest holds less memory. A new width makes them again. The others keep their text and only break its lines again. See Memory below for what it saves.

## Memory

Megabytes the whole app holds, Dart's heap and the engine's, beyond the same app with an empty page. At rest is a few seconds later, after garbage collection; while streaming, garbage not collected yet counts too. The middle of 5 rounds. Less is better.

| | fluffy_markdown | flutter_markdown_plus | turns |
|---|---:|---:|---:|
| 200 chat messages kept open, 1 KB each | **43** | 182 | 190 |
| One README, 49 KB | **42** | 61 | 61 |
| The most while a 24 KB reply streams in | 103 | **96** | 102 |

Most chat apps build only the messages near the screen, where the difference is smaller than with 200 kept open.

## Accuracy

Documents parsed as the specification, or GitHub's own parser, has them. More is better.

| | fluffy_markdown | flutter_markdown_plus | turns |
|---|---:|---:|---:|
| CommonMark 0.31.2 | **652 / 652** | 646 / 652 | 638 / 652 |
| GitHub's extensions | **53 / 53** | 41 / 53 | 41 / 53 |
| Popular READMEs | **32 / 32** | 25 / 32 | 25 / 32 |

[How this is measured, and how to ask for another package](../README.md)
