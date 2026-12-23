# fluffy_render

The layout and drawing engine behind `fluffy_html_view`.

> **You probably want another package.** Use [fluffy_html_view](https://pub.dev/packages/fluffy_html_view) to show HTML or
> [fluffy_svg](https://pub.dev/packages/fluffy_svg) to show SVG.
> This one is a building block of theirs: its API follows their needs and may
> change in any version.

It lays out blocks, lines, flexbox, grid and tables, paints them on a Flutter
canvas, and handles selection, links and widgets placed in the page.

## Example

```dart
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';

/// Apps show HTML with `FluffyHtml` of fluffy_html_view; this is the widget
/// under it.
void main() => runApp(
  const Directionality(
    textDirection: TextDirection.ltr,
    child: HtmlDocumentView(
      html: '<h1>Hello</h1><p>Some <b>bold</b> text.</p>',
      styleSheet: 'h1 { color: teal }',
    ),
  ),
);
```

## License

MIT. See [LICENSE](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_render/LICENSE). The broken-image icon is Chromium's (BSD-3-Clause) and the script tables come from Unicode (Unicode License v3); the same file has the notices.
