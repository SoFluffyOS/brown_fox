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
| Guide, 36 pages | **36** | 76 | – | 76 |
| Text, 1000 pages | **64** | 115 | – | 202 |
| Detailed drawings | **168** | 203 | – | 500 |
| Scan, 300 dpi | **134** | **134** | – | 158 |

## Jumping to a page

Milliseconds to the frame that shows a page far away sharp. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **38** | 49 | – | 81 |
| Text, 1000 pages | **31** | 66 | – | 131 |
| Detailed drawings | **131** | 196 | – | 377 |
| Scan, 300 dpi | 94 | 111 | – | **30** |

## Zooming in

Milliseconds to the frame that shows the page sharp at 2.5 times the size. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | 47 | 74 | – | **22** |
| Text, 1000 pages | **31** | 77 | – | 42 |
| Detailed drawings | **111** | 121 | – | **116** |
| Scan, 300 dpi | **83** | 95 | – | 179 |

## Memory, just opened

Megabytes the whole app holds (Android's total PSS), beyond the same app with an empty page. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **8.1** | 20 | 90 | 37 |
| Text, 1000 pages | **15** | 29 | 98 | 48 |
| Detailed drawings | 47 | **27** | 87 | 311 |
| Scan, 300 dpi | **36** | 48 | 88 | 194 |

## Memory, after reading

The same after ten pages and zooming in. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| Guide, 36 pages | **19** | 33 | 238 | 67 |
| Text, 1000 pages | **31** | 41 | 239 | 97 |
| Detailed drawings | 69 | **43** | 194 | 472 |
| Scan, 300 dpi | 67 | **62** | 188 | 239 |

## App size

Megabytes a release APK for arm64 grows by. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine | flutter_pdfview, default engine | dart_pdf_editor |
|---|---:|---:|---:|---:|
| arm64 APK | **2.0** | 6.2 | 2.7 | 7.0 |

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
