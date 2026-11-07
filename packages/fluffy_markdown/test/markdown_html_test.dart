import 'dart:io';

import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

import 'spec_examples.dart';

/// The HTML written parses to the tree cmark-gfm's HTML parses to, and
/// reads as cmark-gfm writes it.
void main() {
  test('a document reads as cmark-gfm writes it', () {
    expect(
      MarkdownHtml.of(
        '# Title\n\n- [x] done\n- two\n\n> quote\n\n'
        '| a |\n|---|\n| b |\n\n```dart\nx < 1\n```\n\n---\n',
      ),
      '<h1>Title</h1>\n<ul>\n<li><input type="checkbox" checked="" '
      'disabled="" /> done</li>\n<li>two</li>\n</ul>\n<blockquote>\n'
      '<p>quote</p>\n</blockquote>\n<table>\n<thead>\n<tr>\n<th>a</th>\n'
      '</tr>\n</thead>\n<tbody>\n<tr>\n<td>b</td>\n</tr>\n</tbody>\n'
      '</table>\n<pre><code class="language-dart">x &lt; 1\n</code></pre>\n'
      '<hr />\n',
    );
  });

  test('raw HTML shown as text is escaped', () {
    expect(
      MarkdownHtml.of('<b>hi</b>\n', rawHtml: false),
      '<p>&lt;b&gt;hi&lt;/b&gt;</p>\n',
    );
  });

  final examples = [
    ...loadExamples('gfm-extensions.json'),
    ...loadExamples('gfm-regression.json'),
  ];
  for (final example in examples) {
    if (example.html.trim() == '<IGNORE>') continue;
    test('GFM ${example.section} ${example.number}', () {
      expect(
        htmlBody(MarkdownHtml.of(example.markdown)),
        htmlBody(example.html),
      );
    });
  }

  final files = Directory(
    'test/corpus',
  ).listSync().whereType<File>().where((file) => file.path.endsWith('.md'));
  for (final file in files) {
    test('README ${file.uri.pathSegments.last}', () {
      final reference = File(
        file.path.replaceAll(RegExp(r'\.md$'), '.cmark.html'),
      ).readAsStringSync();
      expect(
        htmlBody(MarkdownHtml.of(file.readAsStringSync())),
        htmlBody(withGitHubAlerts(reference)),
      );
    });
  }
}
