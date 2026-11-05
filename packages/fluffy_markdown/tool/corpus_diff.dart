import 'dart:io';

import 'package:fluffy_markdown/testing/testing.dart';
import 'package:markdown/markdown.dart' as md;

/// Compares, for each `NAME.md` in a directory with its cmark-gfm output
/// beside it as `NAME.cmark.html`, the tree fluffy_markdown builds, and
/// the tree package:markdown's HTML parses to, with the tree cmark-gfm's
/// HTML parses to. Prints the first difference of each.
/// With `--dump OUT` it writes each normalized tree to OUT.
/// Usage: dart run tool/corpus_diff.dart DIR [--markdown] [--dump OUT]
void main(List<String> arguments) {
  final directory = Directory(arguments.first);
  final withPackage = arguments.contains('--markdown');
  final dumpAt = arguments.indexOf('--dump');
  final dump = switch (dumpAt >= 0 && dumpAt + 1 < arguments.length) {
    true => Directory(arguments[dumpAt + 1]),
    false => null,
  };
  dump?.createSync(recursive: true);
  void write(String name, String kind, String html) {
    if (dump == null) return;
    File('${dump.path}/$name.$kind.html').writeAsStringSync(html);
  }

  final files =
      directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.md'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  var same = 0;
  var packageSame = 0;
  for (final file in files) {
    final name = file.uri.pathSegments.last;
    final markdown = file.readAsStringSync();
    final reference = File(
      file.path.replaceAll(RegExp(r'\.md$'), '.cmark.html'),
    ).readAsStringSync();
    final expected = htmlBody(reference);
    final actual = markdownBody(markdown);
    write(name, 'cmark', expected);
    write(name, 'fluffy', actual);
    if (actual == expected) {
      same++;
      stdout.writeln('same      $name');
    } else {
      stdout
        ..writeln('DIFFERENT $name')
        ..writeln(_firstDifference(expected, actual));
    }
    if (!withPackage) continue;
    final html = md.markdownToHtml(
      markdown,
      extensionSet: md.ExtensionSet.gitHubFlavored,
    );
    final package = htmlBody(html);
    write(name, 'package', package);
    if (package == expected) {
      packageSame++;
      stdout.writeln('  package:markdown same');
    } else {
      stdout
        ..writeln('  package:markdown differs')
        ..writeln(_firstDifference(expected, package, indent: '    '));
    }
  }
  stdout.writeln(
    'fluffy_markdown: $same / ${files.length} the same as cmark-gfm',
  );
  if (withPackage) {
    stdout.writeln(
      'package:markdown: $packageSame / ${files.length} the same as cmark-gfm',
    );
  }
}

String _firstDifference(
  String expected,
  String actual, {
  String indent = '  ',
}) {
  var index = 0;
  while (index < expected.length &&
      index < actual.length &&
      expected.codeUnitAt(index) == actual.codeUnitAt(index)) {
    index++;
  }
  String around(String text) {
    final start = (index - 120).clamp(0, text.length);
    final end = (index + 120).clamp(0, text.length);
    return text.substring(start, end).replaceAll('\n', r'\n');
  }

  return '${indent}cmark-gfm: ${around(expected)}\n${indent}made:      ${around(actual)}';
}
