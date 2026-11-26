# fluffy_css

The CSS half of the brown_fox engine, a pure-Dart HTML, CSS and JavaScript
engine that draws without a WebView: a tokenizer and parser, selector matching
with an ancestor Bloom filter, and a cascade that resolves flyweight computed
styles for a [`fluffy_core`](https://pub.dev/packages/fluffy_core) document
arena. Pure Dart.

This package exists to back [`fluffy_svg`](https://pub.dev/packages/fluffy_svg)
and the rest of the brown_fox engine. Its API follows their needs and may
change between minor versions; use it if you want the same cascade, not as a
general-purpose library.

## Usage

```dart
import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

final atoms = AtomTable();
final arena = DocumentArena(atoms);
final root = arena.createElement(atoms.intern('div'));
final child = arena.createElement(atoms.intern('p'));
arena.appendChild(root, child);

final engine = StyleEngine(arena)
  ..addAuthorSheet('div { font-size: 20px }');
engine.resolveAll();
print(engine.styleOf(child).fontSize); // 20.0, inherited
```

The tree comes from a parser such as `fluffy_html` (not published) or is built
by hand as above. See `example/example.dart`.
