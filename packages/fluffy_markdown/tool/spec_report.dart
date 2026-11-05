import 'dart:io';

import 'package:fluffy_markdown/testing/testing.dart';

import '../test/spec_examples.dart';

/// Prints how many examples of a spec fixture pass, and each failure with
/// what was expected and what was made.
/// Usage: dart run tool/spec_report.dart [fixture] [example ...]
void main(List<String> arguments) {
  final fixture = switch (arguments.isEmpty) {
    true => 'commonmark-0.31.2.json',
    false => arguments.first,
  };
  final only = {for (final argument in arguments.skip(1)) int.parse(argument)};
  final gfm = fixture.startsWith('gfm');
  var passed = 0;
  var total = 0;
  final failures = StringBuffer();
  for (final example in loadExamples(fixture)) {
    if (only.isNotEmpty && !only.contains(example.number)) continue;
    // Examples that only must not crash.
    if (example.html.trim() == '<IGNORE>') continue;
    total++;
    final expected = htmlBody(example.html);
    String actual;
    try {
      actual = markdownBody(example.markdown, gfm: gfm);
    } on Object catch (error, stack) {
      actual = 'THREW $error\n$stack';
    }
    if (actual == expected) {
      passed++;
      continue;
    }
    failures
      ..writeln('--- example ${example.number} (${example.section})')
      ..writeln(example.markdown)
      ..writeln('expected: $expected')
      ..writeln('actual:   $actual');
  }
  stdout
    ..write(failures)
    ..writeln('$passed / $total passed');
}
