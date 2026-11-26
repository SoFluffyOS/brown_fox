# fluffy_core

Data-oriented building blocks of the brown_fox engine, a pure-Dart HTML, CSS
and JavaScript engine that draws without a WebView. Pure Dart, no
dependencies.

This package exists to back [`fluffy_css`](https://pub.dev/packages/fluffy_css)
and [`fluffy_svg`](https://pub.dev/packages/fluffy_svg), and the rest of the
brown_fox engine. Its API follows their needs and may change between minor
versions; use it if you want the same pieces, not as a general-purpose
library.

## What is in it

- `DocumentArena`: a document as parallel typed arrays, one slot per node. A
  node is an `int` index, never an object.
- `AtomTable`: names (tags, classes, ids, properties) interned as integers.
- `SourceText`: text and attribute values as spans into a buffer, copied only
  when something changes them.
- `FenwickTree`: prefix sums and a search by offset, for stacks of block
  heights.
- Dirty flags, an opcode `Budget`, HTML entity decoding and the event and
  host interfaces the other packages share.

## Usage

```dart
import 'package:fluffy_core/fluffy_core.dart';

final atoms = AtomTable();
final arena = DocumentArena(atoms);
final list = arena.createElement(atoms.intern('ul'));
final item = arena.createElement(atoms.intern('li'));
arena.appendChild(item, arena.createTextNode('one'));
arena.appendChild(list, item);
print(arena.textContent(list)); // one
```

See `example/example.dart`.
