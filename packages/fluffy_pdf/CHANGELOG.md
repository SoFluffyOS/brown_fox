## Unreleased

- `PdfThumbnail`, `PdfThumbnails` and `PdfDocument.render` take `isDark`, for
  pages as dark as the view's. Without it, thumbnails now do what the system is
  set to, as `PdfView` does.
- Flicking through a document with large photos takes much less memory, and the
  page it ends at shows at once. Pages that are out of sight again are no longer
  read, nor their photos decoded.
- `PdfView.trackpadScrollBuilder` scrolls with a trackpad the way the rest of an
  app does, for apps that don't scroll like Flutter's lists.
- On Apple devices, the pages come to rest when a glide can no longer be seen.
  They crept on for seconds.
- Shift and the wheel move a zoomed page sideways on Windows and Linux too.
- The scrollbar can be seen on every background. Beside narrow pages it was
  black on black in a dark app, and white on white in a light one.

## 0.1.0+1

- The README has benchmarks of the released version. The code is the same.

## 0.1.0

First release. Opens, shows and changes PDF files with an engine written in
Dart.

- `PdfView` for assets, files, bytes and URLs, with links, passwords, pinch and
  double tap to zoom, a scrollbar, keys and a `PdfViewController`. Pages run
  down or sideways, freely or one by one, in pairs, and from right to left.
- Only the pages in view and their neighbors are held, and fewer when the
  device runs low on memory.
- A large document from the web can be read while it is downloaded.
- Dark pages, on which photos keep their colors.
- Text can be selected, copied and searched. Screen readers get it too.
- With `PdfEditing`, forms can be filled in and signed, text marked, notes
  added, and lines, arrows and shapes drawn. Its builders take widgets of the
  app. An app that doesn't use it doesn't carry its code.
- All of that works from code too, with undo. `PdfDocument.save` returns the
  changed file, or a flat one that can no longer be edited, and `Xfdf`
  exchanges the answers of a form with other programs.
- `PdfThumbnails`, `PdfOutline`, `PdfPageSlider`, `PdfPageField` and
  `PdfPasswordForm`.
- `PdfDocument` without a view: page sizes, text, links, the table of contents,
  search, and pages as images.
- JPEG, JPEG 2000, JBIG2 and fax images, ICC profiles, and Chinese, Japanese
  and Korean fonts that are not embedded.
- Runs on Android, iOS, macOS, Windows, Linux and the web.
- No script in a file is ever run.
