import 'package:bench_harness/bench_harness.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_bench/markdown_contestant.dart';

class FlutterMarkdownPlus extends MarkdownContestant {
  const FlutterMarkdownPlus();

  @override
  String get label => 'flutter_markdown_plus';

  @override
  List<String> get packages => const ['flutter_markdown_plus', 'markdown'];

  @override
  String get note =>
      'Parses with `package:markdown`, which the parsing and accuracy rows '
      'measure directly.';

  @override
  void parse(String markdown) => keep(
    md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(markdown).length,
  );

  @override
  void Function(String soFar) startStream() => parse;

  @override
  Widget view(String markdown, {Key? key}) =>
      MarkdownBody(data: markdown, key: key);

  @override
  String html(String markdown, {required bool gfm}) => md.markdownToHtml(
    markdown,
    extensionSet: switch (gfm) {
      true => md.ExtensionSet.gitHubFlavored,
      false => md.ExtensionSet.commonMark,
    },
  );
}
