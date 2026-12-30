# PDF benchmarks

<!-- Written by benchmarks/pdf/run.py from results/2026-12-30.json. -->

Run on 2026-12-30: Google Pixel 7, Android 17, Flutter 3.50.4, release build. Times are the middle one of 12 samples, memory of 3. Bold is the best, and anything within 5% of it.

| | Versions | |
|---|---|---|
| **fluffy_pdf** | fluffy_pdf 0.1.0 | Measured from this repository. |
| **flutter_pdfview, Rust engine** | flutter_pdfview 2.11.0, flutter_pdfview_android_rust 0.1.5 | Adding the second package turns the engine on. |
| **flutter_pdfview, default engine** | flutter_pdfview 2.11.0 | Android draws it outside Flutter's frames, so its times can't be taken the same way. |
| **dart_pdf_editor** | dart_pdf_editor 16.6.0 | An editor too, which the others aren't. Its zoom ends up closer and at another place, on the guide at mostly empty paper, so its zoom times don't compare. |

## Opening

Milliseconds from asking for the document to the frame that shows its first page sharp. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **37** | 84 | – | 90 |
| Text, 1000 pages | **65** | 120 | – | 202 |
| Detailed drawings | **174** | 222 | – | 513 |
| Scan, 300 dpi | 133 | **123** | – | 163 |

## Jumping to a page

Milliseconds to the frame that shows a page far away sharp. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **40** | 43 | – | 66 |
| Text, 1000 pages | **24** | 52 | – | 113 |
| Detailed drawings | **123** | 180 | – | 364 |
| Scan, 300 dpi | 89 | 102 | – | **24** |

## Zooming in

Milliseconds to the frame that shows the page sharp at 2.5 times the size. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | 42 | 75 | – | **18** |
| Text, 1000 pages | **41** | 84 | – | 48 |
| Detailed drawings | **103** | 127 | – | 117 |
| Scan, 300 dpi | **73** | 98 | – | 173 |

## Memory, just opened

Megabytes the whole app holds (Android's total PSS), beyond the same app with an empty page. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **9.6** | 18 | 84 | 37 |
| Text, 1000 pages | **16** | 30 | 98 | 50 |
| Detailed drawings | 44 | **27** | 87 | 311 |
| Scan, 300 dpi | **39** | 49 | 88 | 174 |

## Memory, after reading

The same after ten pages and zooming in. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **22** | 31 | 231 | 68 |
| Text, 1000 pages | **34** | 41 | 241 | 99 |
| Detailed drawings | 66 | **43** | 193 | 472 |
| Scan, 300 dpi | **63** | **63** | 188 | 247 |

## App size

Megabytes a release APK for arm64 grows by. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| arm64 APK | **2.1** | 6.2 | 2.7 | 7.0 |

## Parity

Run on 2026-12-30, on a Mac. How many pages look different from what PDFium 161.0.8216.0, the engine of Chrome, draws. PDF has no official test for how a page has to look, and PDFium has bugs too, so this shows how alike the engines are, not which is right. Only the first page of each file is drawn, 1600 pixels wide. A page differs clearly if more than 5% of it has another color. The Rust engine is built from the commit in `documents.py`. Less is better, except in the last row.

We don't aim for zero. We looked at every page of ours that still differs, and as far as we can tell each has one of these reasons: PDFium leaves something out or draws it against the specification, it rounds the size of patterns to whole pixels, or the file has no font of its own and the two pick different ones.

**pdf.js: 1108 pages.** The test files of pdf.js, Firefox's viewer. We fixed our bugs with them, and the Rust engine's library tests with files of theirs too.

| | fluffy_pdf | flutter_pdfview, Rust engine |
|---|---:|---:|
| Pages that clearly differ | **21** | 38 |
| Pages not drawn at all | **0** | 4 |
| Pages wrongly blank | **0** | 4 |
| Pages closer to PDFium than the other engine's | 101 | **122** |

**others: 282 pages.** Files of six other projects: Poppler, pdfminer.six, pdfplumber, pypdf, and two of the PDF Association. When we first drew them, at half the size, 15 of our pages differed and 10 of the Rust engine's; we have fixed bugs with them since.

| | fluffy_pdf | flutter_pdfview, Rust engine |
|---|---:|---:|
| Pages that clearly differ | **1** | 3 |
| Pages not drawn at all | **0** | **0** |
| Pages wrongly blank | **0** | **0** |
| Pages closer to PDFium than the other engine's | 21 | **30** |

[How this is measured, and how to ask for another package](../README.md)
