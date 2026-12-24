import 'dart:convert';
import 'dart:io';

import 'package:bench_harness/bench_harness.dart';
import 'package:fluffy_markdown/testing/testing.dart';
import 'package:markdown_bench/markdown_contestant.dart';

const String _table = 'accuracy';

/// Counts the documents whose HTML makes the same tree as the expected HTML.
void recordAccuracy(MarkdownContestant contestant) {
  _recordSuite(
    contestant,
    'CommonMark 0.31.2',
    'commonmark-0.31.2',
    gfm: false,
  );
  _recordSuite(contestant, "GitHub's extensions", 'gfm-extensions', gfm: true);
  _recordReadmes(contestant);
}

void _recordSuite(
  MarkdownContestant contestant,
  String row,
  String fixture, {
  required bool gfm,
}) {
  final file = File('${BenchSettings.documents}/fixtures/$fixture.json');
  var right = 0;
  for (final example in jsonDecode(file.readAsStringSync()) as List<Object?>) {
    if (example case {
      'markdown': final String markdown,
      'html': final String html,
    } when html.trim() != '<IGNORE>') {
      final matches = _matches(contestant, markdown, [html], gfm: gfm);
      if (matches) right++;
    }
  }
  record(_table, row, right);
}

void _recordReadmes(MarkdownContestant contestant) {
  final documents = Directory(
    '${BenchSettings.documents}/corpus',
  ).listSync().whereType<File>().where((file) => file.path.endsWith('.md'));
  var right = 0;
  for (final document in documents) {
    final reference = File(
      document.path.replaceAll(RegExp(r'\.md$'), '.cmark.html'),
    ).readAsStringSync();
    // GitHub makes alerts of `[!NOTE]` quotes after its parser is done, so
    // both ways of writing them are right.
    final expected = [reference, withGitHubAlerts(reference)];
    final markdown = document.readAsStringSync();
    if (_matches(contestant, markdown, expected, gfm: true)) right++;
  }
  record(_table, 'Popular READMEs', right);
}

bool _matches(
  MarkdownContestant contestant,
  String markdown,
  List<String> expected, {
  required bool gfm,
}) {
  try {
    final tree = htmlBody(contestant.html(markdown, gfm: gfm));
    return expected.any((html) => htmlBody(html) == tree);
  } on Object {
    // A parser that throws on a document got it wrong.
    return false;
  }
}
