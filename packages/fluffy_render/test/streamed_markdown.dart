import 'package:markdown/markdown.dart' as md;

/// A reply as an agent writes one: headings, paragraphs, code fences that
/// open and close, lists and tables that grow a row at a time, a quote, a
/// diagram, a task list and a rule.
const streamedReply = '''
## Streaming *replies*

The engine keeps what an update leaves alone and parses the `tail` again, see [the plan](https://example.com/plan).

```dart
void main() {
  final tail = parse(reply);
  print(tail.length);
}
```

- first item with `code`
- second item
  - nested one
  - nested two
- third item

1. **one**: a numbered item
2. **two**: another

| Name | Cost | Notes |
| --- | ---: | --- |
| parse | 1 ms | the tail only |
| style | 2 ms | new nodes |
| layout | 3 ms | and the body |

> A quote that runs over a line or two, with *emphasis* in it.

```mermaid
graph TD
  reply --> parse
  parse --> layout
```

- [x] done task
- [ ] open task

---

### After the rule

A last paragraph.
''';

/// The HTML a host shows after each cut of [reply] every [stride]
/// characters, converted as a chat converts Markdown, the whole reply last.
List<String> streamedHtml({String reply = streamedReply, int stride = 7}) => [
  for (var end = stride; end < reply.length; end += stride)
    _html(reply.substring(0, end)),
  _html(reply),
];

String _html(String markdown) =>
    md.markdownToHtml(markdown, extensionSet: md.ExtensionSet.gitHubFlavored);
