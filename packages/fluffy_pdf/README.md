<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_pdf/doc/screenshots/banner.webp" alt="fluffy_pdf: a fast PDF viewer for Flutter, written in Dart" width="100%">
</p>

<h1 align="center">fluffy_pdf</h1>

<p align="center">
  <b>A fast PDF viewer for Flutter, written in Dart. No native library, no platform view.</b>
</p>

<p align="center">
  <a href="https://pub.dev/packages/fluffy_pdf"><img src="https://img.shields.io/pub/v/fluffy_pdf?logo=dart" alt="pub package"></a>
  <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_pdf/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/Flutter-3.41%2B-02569B?logo=flutter" alt="Flutter 3.41 or later">
  <a href="https://github.com/sponsors/simonpham"><img src="https://img.shields.io/badge/sponsor-SoFluffy-db61a2" alt="Sponsor"></a>
</p>

<p align="center">
  <a href="#getting-started"><b>Getting started</b></a> · <a href="#benchmarks"><b>Benchmarks</b></a> · <a href="#compared-with-other-packages"><b>Compared</b></a> · <a href="#coming-from-flutter_pdfview"><b>Coming from flutter_pdfview</b></a> · <a href="https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_pdf/doc/internals.md"><b>Internals</b></a>
</p>

Showing a PDF usually means shipping a native engine: megabytes for every platform, or a platform view that doesn't scroll and clip like the rest of your app.

**fluffy_pdf** reads the file in Dart and draws it with Flutter. It's a widget like any other, and it's fast.

- **Quick to open.** A 36-page guide is sharp in 37 ms on a Pixel 7, against 84 ms with flutter_pdfview's Rust engine.
- **Small.** It adds 2.3 MB to an empty arm64 Android app, against 6.2 MB for that engine. Editing takes another 0.9 MB and opening from a URL 0.3 MB, and only apps that use them pay for them.
- **Checked against Chrome.** Its pages are compared with those of PDFium, Chrome's PDF engine, on 1,390 public files.

## Getting started

```sh
flutter pub add fluffy_pdf
```

```dart
import 'package:fluffy_pdf/fluffy_pdf.dart';

PdfView(PdfSourceRef.file(path))
```

## What you get

<table>
  <tr>
    <td width="78%"><img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_pdf/doc/screenshots/pages.webp" alt="A page with a highlight and drawings, a form that is filled in, and a dark page whose photo keeps its colors" width="100%"></td>
    <td width="22%"><img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_pdf/doc/screenshots/scrolling.webp" alt="The example app scrolling through a trail guide and zooming into a page" width="100%"></td>
  </tr>
</table>

The [example](https://github.com/SoFluffyOS/brown_fox/tree/develop/packages/fluffy_pdf/example) has all of this in one screen.

### Any source

```dart
PdfView(const PdfSourceRef.asset('assets/guide.pdf'))
PdfView(PdfSourceRef.file(path))
PdfView(PdfSourceRef.bytes(bytes), password: 'secret')
PdfView(PdfSourceRef.network(Uri.parse('https://example.com/guide.pdf')))
```

Files are read piece by piece, as pages are shown. A large document on the web shows its pages while the rest is still coming, if the server can send parts of a file; otherwise it's downloaded first, and `loadingBuilder` gets how much of it is there. Give it `headers` if the server needs them, or `keptAt` to keep the file for the next time.

Apps need permission to open documents from the web:

- **Android:** `<uses-permission android:name="android.permission.INTERNET"/>` in `android/app/src/main/AndroidManifest.xml`, inside `<manifest>`. Flutter only adds it to debug and profile builds, so without it just the released app fails.
- **macOS:** the key `com.apple.security.network.client`, set to true, in `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`.
- **Web:** nothing in the app, but the server has to let your site read the file (CORS).

### Long documents

Scrolling is virtual. Only the pages on screen and one on either side are loaded, and the others are freed as you scroll. The whole document is one surface rather than a widget per page, so a thousand pages scroll like ten. When the device runs low on memory, the pages out of sight go too.

### Pages your way

Down or sideways, freely or page by page, alone or in pairs like an open book, from left to right or from right to left:

<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_pdf/doc/screenshots/layouts.webp" alt="The same document scrolling down, turning page by page, and turning in pairs" width="100%">
</p>

```dart
PdfView(
  source,
  scrollDirection: Axis.horizontal,
  isPaged: true,
  spread: PdfSpread.cover,
  readingDirection: TextDirection.rtl,
)
```

`PdfSpread.auto` shows pairs only where there's room for them, such as on a tablet held sideways.

### Moving around

Scroll, pinch, double tap, or use the mouse and keyboard. Links inside the document work by themselves; `onLink` gets the ones that lead out of it.

```dart
final controller = PdfViewController();

PdfView(source, controller: controller, onLink: (uri) => open(uri));

controller.jumpToPage(41); // Pages count from 0.
await controller.animateToPage(0);
await controller.animateZoom(2.5);
```

### Selection and search

Select text with a long press or by dragging the mouse, then copy it. Search marks every match and shows the first.

<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_pdf/doc/screenshots/search.webp" alt="Selected text with a button to copy it, and every match of a search marked" width="100%">
</p>

```dart
await controller.search('needle');
print('${controller.currentMatch + 1} of ${controller.matches.length}');
controller.nextMatch();

final text = await controller.selectedText();
```

Screen readers get the lines, links and form fields of the pages in view.

### Forms

The view shows forms and marks as they are. Pass `editing` to change them:

```dart
PdfView(source, controller: controller, editing: const PdfEditing())
```

Tap a field to fill it in: text, checkboxes, lists, and signatures drawn with a finger. The Tab key goes to the next one. The same works from code, even without `editing`, and `save` returns the filled in file:

```dart
final document = controller.document;
await document?.fillForm({'name': ['Ada'], 'country': ['jp']});
final bytes = await document?.save();
final printed = await document?.save(isFlat: true); // Can't be edited anymore.
```

`Xfdf.encode` and `Xfdf.decode` exchange the answers with Acrobat and other programs.

### Highlights and notes

With `editing`, select text and choose Highlight or Underline. Tap a mark to give it another color or delete it. For a button in your own toolbar, set what every selection becomes:

```dart
controller.markMode = PdfAnnotationKind.highlight;
controller.markColor = const Color(0xFF6BD66B);
controller.markMode = PdfAnnotationKind.note; // A tap puts a note there.
await controller.document?.undo();
```

They're saved as regular PDF annotations, so other viewers show them too.

### Drawing

Draw freehand, or add rectangles, ellipses, lines and arrows. Choose what to draw from your own toolbar:

```dart
controller.markMode = PdfAnnotationKind.ink; // Or rectangle, ellipse, line, arrow.
controller.markColor = const Color(0xFFE5392B);
controller.lineWidth = 3;
controller.markMode = null; // Back to reading.
```

One finger draws and two still zoom. Once a pen has been used, fingers only move the page, so a hand can rest on it. After that, tap a drawing to change its color or delete it, and drag it to move it. `addAnnotation` draws from code.

### Your own editing UI

`fieldBuilder` and `annotationBuilder` replace the text fields, lists, signature sheet and buttons that come with the package. They get an object that knows where the field is and what can be done with it:

```dart
PdfView(
  source,
  editing: PdfEditing(
    fieldBuilder: (context, edit) => switch (edit.field.kind) {
      PdfFieldKind.comboBox => edit.beside(
        Material(
          child: ListView(
            children: [
              for (final choice in edit.field.choices)
                ListTile(
                  title: Text(choice.label),
                  onTap: () async {
                    await edit.fill([choice.value]);
                    edit.close();
                  },
                ),
            ],
          ),
        ),
        height: 240,
      ),
      _ => null, // Everything else stays as it is.
    },
    annotationBuilder: (context, edit) => edit.beside(
      FilledButton(onPressed: edit.remove, child: const Text('Remove')),
    ),
  ),
)
```

`over` puts a widget on the field and `beside` next to it, and both follow as the page moves. For something else, such as a dialog, return a `SizedBox.shrink()`, open it from `onFieldFocused`, and set `controller.openField` to null when it's done.

### Ready-made parts

Give them the same `controller` as the view, and put them wherever you like:

<p align="center">
  <img src="https://raw.githubusercontent.com/SoFluffyOS/brown_fox/develop/packages/fluffy_pdf/doc/screenshots/parts.webp" alt="Thumbnails on the left, the page number and table of contents on the right, and a page slider below a document" width="100%">
</p>

| Widget | What it is |
|---|---|
| `PdfThumbnails` | All the pages to pick from. `PdfThumbnail` is a single one |
| `PdfOutline` | The table of contents |
| `PdfPageSlider` | Drags through the pages |
| `PdfPageField` | The page number, to type another one |
| `PdfPasswordForm` | Asks for the password, as the view's `passwordBuilder` |

None of them needs Material or Cupertino.

### Your own look

`isDark` shows pages light on dark, but keeps the colors of photos; pass null to follow the system. `pageOverlayBuilder` puts your widgets on a page. The selection toolbar needs neither Material nor Cupertino, and `toolbarBuilder` swaps it for the one of your app:

```dart
PdfView(
  source,
  isDark: true,
  toolbarBuilder: (context, anchors, items) =>
      AdaptiveTextSelectionToolbar.buttonItems(
        anchors: anchors,
        buttonItems: items,
      ),
)
```

### Without a view

```dart
final document = await PdfDocument.open(PdfSourceRef.file(path));
final text = await document.text(0);
final outline = await document.outline();
final matches = await document.search('needle').toList();
final image = await document.render(0, width: 1200);
await document.close();
```

`PdfView.document(document)` shows one that is already open.

## Options

| Option | What it does |
|---|---|
| `password` | Opens a protected document |
| `controller` | Moves the view, searches, and tells where it is |
| `initialPage`, `initialZoom` | Where to start |
| `scrollDirection`, `isPaged` | Down or sideways, freely or page by page |
| `spread`, `readingDirection` | Pages in pairs, and from which side they're read |
| `fit` | Fits the width of a page (the default), or all of it |
| `minZoom`, `maxZoom` | How far to zoom. From 1 to 8 by default |
| `isScrollable`, `hasDoubleTapZoom`, `followsLinks` | Turn off what you don't want |
| `pageGap`, `pageColor` | The space between pages, and the color of the paper |
| `isDark` | Shows pages light on dark, except photos. Null follows the system |
| `matchColor`, `currentMatchColor` | The colors of what was found |
| `editing` | Fills in forms, marks text and draws. See below |
| `isSelectable`, `toolbarBuilder` | Text selection, and the buttons it shows |
| `pageOverlayBuilder` | Your own widgets on a page |
| `hasScrollbar` | Shows a scrollbar |
| `trackpadScrollBuilder` | Scrolls with a trackpad the way the rest of your app does |
| `onReady`, `onTap`, `onLink`, `onPageChanged`, `onZoomChanged`, `onSelectionChanged` | Called when it happens. `onLink` is for links that lead out |
| `loadingBuilder`, `passwordBuilder`, `errorBuilder` | What shows until a document is open, or when it can't be |
| `focusNode`, `autofocus` | Keyboard focus |

`PdfEditing` has its own:

| Option | What it does |
|---|---|
| `canFillForms`, `canAnnotate` | Turn off one of the two |
| `author` | Who new notes are from |
| `fieldBuilder`, `annotationBuilder` | Your own widgets for them |
| `onFieldChanged`, `onFieldFocused`, `onAnnotationSelected` | Called when it happens |
| `fieldColor`, `accentColor`, `labels` | Colors, and the words on buttons |

## Benchmarks

### Speed

Milliseconds until the page is sharp on screen. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine |
|---|---:|---:|
| Open a 36-page guide | **37** | 84 |
| Open 1000 pages of text | **65** | 120 |
| Open detailed drawings | **174** | 222 |
| Open a 300 dpi scan | 133 | **123** |
| Jump to a page, guide | **40** | 43 |
| Jump to a page, text | **24** | 52 |
| Jump to a page, drawings | **123** | 180 |
| Jump to a page, scan | **89** | 102 |
| Zoom in, guide | **42** | 75 |
| Zoom in, text | **41** | 84 |
| Zoom in, drawings | **103** | 127 |
| Zoom in, scan | **73** | 98 |

### Memory

Megabytes the app holds after ten pages and zooming in, beyond the same app with an empty page. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine |
|---|---:|---:|
| Guide, 36 pages | **22** | 31 |
| Text, 1000 pages | **34** | 41 |
| Detailed drawings | 66 | **43** |
| Scan, 300 dpi | **63** | **63** |

Medians on 30 December 2026: fluffy_pdf 0.1.0 in release builds on a Pixel 7, Android 17, Flutter 3.50.4, with flutter_pdfview 2.11.0 and flutter_pdfview_android_rust 0.1.5. Other phones haven't been measured yet.

### Accuracy

The first page of 1,390 public test files, against what PDFium draws. A page clearly differs if more than 5% of it has another color. Less is better.

| | fluffy_pdf | flutter_pdfview, Rust engine |
|---|---:|---:|
| Pages that clearly differ | **22** | 41 |
| Pages missing or blank | **0** | 8 |

Bugs were fixed with these files, so expect a little less from files nobody has tried. Where the differences are small, the Rust engine is closer more often.

fluffy_pdf is not the best choice everywhere. It takes more memory on detailed drawings, the Rust engine opened the scan a little sooner, and [dart_pdf_editor](https://pub.dev/packages/dart_pdf_editor) jumps to a page of a scan in 24 ms.

[RESULTS.md](https://github.com/SoFluffyOS/brown_fox/blob/develop/benchmarks/pdf/RESULTS.md) has every table, with two more viewers and how to run them.

## Compared with other packages

| | fluffy_pdf | [flutter_pdfview](https://pub.dev/packages/flutter_pdfview) | [pdfrx](https://pub.dev/packages/pdfrx) | [dart_pdf_editor](https://pub.dev/packages/dart_pdf_editor) | [Syncfusion](https://pub.dev/packages/syncfusion_flutter_pdfviewer) |
|---|:---:|:---:|:---:|:---:|:---:|
| License | MIT | MIT | MIT | Apache 2.0 | Commercial, or free for small companies |
| Draws with | Dart | The system, or Rust | PDFium | Dart | The system |
| Android, iOS, macOS, web | ✅ | ✅ | ✅ | ✅ | ✅ |
| Windows, Linux | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Reading** | | | | | |
| Search, text selection, table of contents, passwords | ✅ | Some engines | ✅ | ✅ | ✅ |
| Sideways scrolling | ✅ | Some engines | ✅ | ✅ | ✅ |
| Page by page | ✅ | Some engines | ✅ | — | ✅ |
| Two pages side by side | ✅ | Some engines | ✅ | ✅ | — |
| Right-to-left page order | ✅ | Some engines | ✅ | — | ✅ |
| Dark pages | ✅ | ✅ | ✅ | ✅ | — |
| Pictures keep their colors on dark pages | ✅ | — | ✅ | — | — |
| Shows pages before the download ends | ✅ | Rust engine, opt-in | Opt-in | ✅ | — |
| **Changing** | | | | | |
| Fill in forms | ✅ | — | — | ✅ | ✅ |
| Highlights and notes saved in the PDF | ✅ | — | — | ✅ | ✅ |
| Your own widgets for form fields | ✅ | — | — | — | — |
| Freehand drawing and shapes | ✅ | — | — | ✅ | — |
| Form scripts, such as totals | — | — | — | Common ones | — |
| Sign with a certificate | — | — | — | ✅ | — |
| Rearrange and combine pages | — | — | ✅ | ✅ | — |

A dash means we didn't find it in the package's documentation or code, so you may still be able to build it yourself. "Some engines" means it depends on the platform or the engine you choose. Checked on December 30, 2026, with flutter_pdfview 2.11.0, pdfrx 3.9.2, dart_pdf_editor 16.6.0 and Syncfusion 36.1.32. If something is wrong or out of date, please [tell us](https://github.com/SoFluffyOS/brown_fox/issues).

**Which one to choose?** fluffy_pdf for reading, forms, notes and drawing in a small app. dart_pdf_editor for a complete editor. pdfrx to use PDFium itself or to rearrange pages. flutter_pdfview if you want the system's own viewer.

## Coming from flutter_pdfview

| flutter_pdfview | fluffy_pdf |
|---|---|
| `PDFView(filePath: path)` | `PdfView(PdfSourceRef.file(path))` |
| `PDFView(pdfData: bytes)` | `PdfView(PdfSourceRef.bytes(bytes))` |
| `PDFView(source: PdfSource.asset(name))` | `PdfView(PdfSourceRef.asset(name))` |
| `PDFView(source: PdfSource.network(url))` | `PdfView(PdfSourceRef.network(Uri.parse(url)))` |
| `defaultPage` | `initialPage` |
| `swipeHorizontal`, `pageFling` | `scrollDirection`, `isPaged` |
| `fitPolicy: FitPolicy.BOTH` | `fit: PdfFit.page` |
| `colorMode: PdfColorMode.dark` | `isDark: true` |
| `enableTextSelection` | `isSelectable` |
| `onLinkHandler` | `onLink` |
| `onViewCreated` | Pass a `PdfViewController` |
| `setPage(3)` | `jumpToPage(3)` |
| `searchText(query)` | `search(query)` |
| `getOutline()` | `controller.document?.outline()` |

## What it doesn't do

- Run the scripts in a form, such as those that add up a total. No script in a PDF is ever run, on purpose.
- Sign with a certificate. Signatures are drawings.
- Rearrange or combine pages.
- Tell a photo that fills the page from a scan. On dark pages, both turn dark.
- Bring Asian fonts. If a file has none of its own, the system's are used.
- Read streams compressed with Brotli, or show overprinting.

## Platforms

Android, iOS, macOS, Windows, Linux and the web. Windows was tried on Windows 11, and Linux on Ubuntu 26.04 under WSL; speed and memory have not been measured on either yet. On the web, files on disk can't be read, and the engine shares the main thread.

## Contributing

Bug reports and ideas are welcome on [GitHub](https://github.com/SoFluffyOS/brown_fox/issues). A small file that shows the problem helps the most.

## Sponsor

If fluffy_pdf saves you time, consider [sponsoring its development](https://github.com/sponsors/simonpham).

## License

MIT. See [LICENSE](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_pdf/LICENSE). Some fonts, tables and code come from other open source projects; the same file has their notices.

Happy Coding 🦊
