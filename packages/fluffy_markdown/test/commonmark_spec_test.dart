import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

import 'spec_examples.dart';

/// Every example of the CommonMark 0.31.2 spec makes the tree its HTML
/// parses to, with GitHub's extensions off.
void main() {
  for (final example in loadExamples('commonmark-0.31.2.json')) {
    test('example ${example.number} (${example.section})', () {
      expect(
        markdownBody(example.markdown, gfm: false),
        htmlBody(example.html),
      );
    });
  }
}
