# HTML benchmarks

<!-- Written by benchmarks/run.py from results/2026-12-24.json. -->

Run on 2026-12-24: Apple M2 Pro, macOS 26.6.1, Flutter 3.50.4, release build. Each number is the middle one of 3 rounds. Bold is the best, and anything within 5% of it.

| | Versions | |
|---|---|---|
| **fluffy_html_view** | fluffy_html_view 0.1.0 |  |
| **flutter_widget_from_html_core** | flutter_widget_from_html_core 0.18.0 | Builds in the same frame (`buildAsync: false`), so its whole work is timed, and without its cache, so each turn does that work. |

## Showing a page

Milliseconds of the frame that first shows it. Less is better.

| | fluffy_html_view | flutter_widget_from_html_core |
|---|---:|---:|
| README, 6 KB | 5.6 | **4.2** |
| README, 26 KB | 23 | **22** |
| README, 49 KB | 49 | **39** |

## Adding a line

Milliseconds of the frame after the last line gets longer, as when a page streams in. Less is better.

| | fluffy_html_view | flutter_widget_from_html_core |
|---|---:|---:|
| README, 6 KB | **0.39** | 2.4 |
| README, 26 KB | **0.56** | 7.7 |
| README, 49 KB | **0.77** | 16 |

## Changing the width

Milliseconds of the frame after the page gets narrower, with the same widget, as when a window is resized. Less is better.

| | fluffy_html_view | flutter_widget_from_html_core |
|---|---:|---:|
| README, 6 KB | 5.3 | **0.49** |
| README, 26 KB | 22 | **3.1** |
| README, 49 KB | 38 | **3.8** |

Why fluffy_html_view is slower here: it lets go of its laid-out text once a page is drawn, and of the whole document when the page is small, so a page at rest holds less memory. A new width makes them again. The others keep their text and only break its lines again. See Memory below for what it saves.

## Memory

Megabytes the whole app holds, Dart's heap and the engine's, beyond the same app with an empty page. At rest is a few seconds later, after garbage collection. The middle of 5 rounds. Less is better.

| | fluffy_html_view | flutter_widget_from_html_core |
|---|---:|---:|
| 200 comments kept open, 1 KB each | **35** | 128 |
| One README, 49 KB | **39** | 42 |

[How this is measured, and how to ask for another package](../README.md)
