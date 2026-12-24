import 'dart:io';

import 'package:bench_harness/bench_harness.dart';

const String _section = '''
## Moving the team to the new build system

Short version: we switch on **Monday the 3rd**, and nobody has to change how they run `tests`.

- Builds share a **remote cache**, so a clean checkout takes about *four minutes* instead of twenty.
- The `make` targets stay, but they call the new tool underneath.
- CI posts a link to the [build profile](https://example.com/profile) on every pull request.

1. Install the new CLI with `brew install buildkit`.
2. Run `buildkit doctor` once. It checks your toolchain and fixes what it can.

```yaml
package: payments
deps:
  - //core/money
  - //core/http
```

| Week | What happens | Owner |
| --- | --- | --- |
| 1 | Shadow builds, nothing changes for you | Platform |
| 2 | CI switches over | Platform |

> If a build is slower than before, **do not work around it**. Post the profile link and we will look the same day.

Thanks for bearing with us. The first week will be bumpy, and the second one *much* better.

''';

/// A chat reply of at least [length] characters.
String replyOf(int length) =>
    _section * ((length + _section.length - 1) ~/ _section.length);

/// A README of the test documents, without its pictures: loading them would
/// be timed too.
String readme(String name) => File('${BenchSettings.documents}/corpus/$name.md')
    .readAsStringSync()
    .replaceAll(RegExp(r'\[!\[[^\]]*\]\([^)]*\)\]\([^)]*\)'), '')
    .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '')
    .replaceAll(RegExp('<img[^>]*>'), '');
