import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

import 'spec_examples.dart';

/// The examples of GitHub's extensions, from cmark-gfm's spec and
/// extension tests, make the tree their HTML parses to.
void main() {
  for (final example in loadExamples('gfm-extensions.json')) {
    // An example that must only not throw.
    final mustNotThrow = example.html.trim() == '<IGNORE>';
    test('example ${example.number} (${example.section})', () {
      final made = markdownBody(example.markdown);
      if (mustNotThrow) return;
      expect(made, htmlBody(example.html));
    });
  }
}
