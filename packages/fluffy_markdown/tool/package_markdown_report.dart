import 'dart:io';

import 'package:fluffy_markdown/testing/testing.dart';
import 'package:markdown/markdown.dart' as md;

import '../test/spec_examples.dart';

/// How package:markdown's HTML for each spec example parses compared with
/// the HTML the spec expects: failures counted by section.
/// Usage: dart run tool/package_markdown_report.dart [fixture] [--show]
void main(List<String> arguments) {
  final fixture = arguments.firstWhere(
    (argument) => argument.endsWith('.json'),
    orElse: () => 'commonmark-0.31.2.json',
  );
  final show = arguments.contains('--show');
  final gfm = fixture.startsWith('gfm');
  final bySection = <String, int>{};
  var passed = 0;
  var total = 0;
  for (final example in loadExamples(fixture)) {
    if (example.html.trim() == '<IGNORE>') continue;
    total++;
    String html;
    try {
      html = md.markdownToHtml(
        example.markdown,
        extensionSet: switch (gfm) {
          true => md.ExtensionSet.gitHubFlavored,
          false => md.ExtensionSet.commonMark,
        },
      );
    } on Object catch (error) {
      html = 'THREW $error';
    }
    if (htmlBody(html) == htmlBody(example.html)) {
      passed++;
      continue;
    }
    bySection.update(example.section, (count) => count + 1, ifAbsent: () => 1);
    if (show) {
      stdout
        ..writeln('--- ${example.number} ${example.section}')
        ..writeln(example.markdown)
        ..writeln('expected: ${htmlBody(example.html)}')
        ..writeln('package:  ${htmlBody(html)}');
    }
  }
  final sections = bySection.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final MapEntry(:key, :value) in sections) {
    stdout.writeln('$value\t$key');
  }
  stdout.writeln('package:markdown $passed / $total');
}
