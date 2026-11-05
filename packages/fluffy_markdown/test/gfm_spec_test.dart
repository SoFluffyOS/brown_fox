import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

import 'spec_examples.dart';

/// The examples of GitHub's extensions, from cmark-gfm's spec and
/// extension tests, and its regression tests (with the HTML cmark-gfm
/// writes for them with GitHub's extensions on), make the tree their HTML
/// parses to.
void main() {
  final examples = [
    ...loadExamples('gfm-extensions.json'),
    ...loadExamples('gfm-regression.json'),
  ];
  for (final example in examples) {
    // An example that must only not throw.
    final mustNotThrow = example.html.trim() == '<IGNORE>';
    test('${example.section} ${example.number}', () {
      final made = markdownBody(example.markdown);
      if (mustNotThrow) return;
      expect(made, htmlBody(example.html));
    });
  }
}
