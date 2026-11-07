import 'dart:io';

import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

/// Each README of the corpus (test/corpus/sources.tsv) makes the tree that
/// cmark-gfm's HTML for it parses to, with the alerts GitHub makes of its
/// quotes.
void main() {
  final files =
      Directory('test/corpus')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.md'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    test(file.uri.pathSegments.last, () {
      final reference = File(
        file.path.replaceAll(RegExp(r'\.md$'), '.cmark.html'),
      ).readAsStringSync();
      expect(
        markdownBody(file.readAsStringSync()),
        htmlBody(withGitHubAlerts(reference)),
      );
    });
  }
}
