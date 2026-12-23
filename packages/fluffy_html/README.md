# fluffy_html

An HTML parser that writes into the document arena of `fluffy_core`. Pure Dart.

> **You probably want another package.** Use [fluffy_html_view](https://pub.dev/packages/fluffy_html_view) to show HTML or
> [fluffy_svg](https://pub.dev/packages/fluffy_svg) to show SVG.
> This one is a building block of theirs: its API follows their needs and may
> change in any version.

It has a tokenizer and a tree builder that read the source once and copy text
only when they must, parsing of a changed tail alone, and `DocumentFormat`,
which a format other than HTML implements to be shown by the same view.

## Example

```dart
import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';

void main() {
  final arena = DocumentArena(AtomTable());
  HtmlParser(arena).parse(const StringSourceText('<p>One <b>two</b></p>'));
  print(arena.textContent(0)); // One two
}
```

## License

MIT. See [LICENSE](https://github.com/SoFluffyOS/brown_fox/blob/develop/packages/fluffy_html/LICENSE).
