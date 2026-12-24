import 'package:bench_harness/bench_harness.dart';
import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html_view/fluffy_html_view.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:flutter/widgets.dart';
import 'package:markdown_bench/markdown_contestant.dart';

class Fluffy extends MarkdownContestant {
  const Fluffy();

  @override
  String get label => 'fluffy_markdown';

  @override
  List<String> get packages => const ['fluffy_markdown', 'fluffy_html_view'];

  @override
  String get note => 'Drawn by `fluffy_html_view`.';

  @override
  void parse(String markdown) {
    final arena = DocumentArena(AtomTable());
    MarkdownDocument().build(arena, markdown);
    keep(arena.length);
  }

  @override
  void Function(String soFar) startStream() {
    final arena = DocumentArena(AtomTable());
    final document = MarkdownDocument()..build(arena, '');
    return (soFar) => keep(document.update(arena, soFar));
  }

  @override
  Widget view(String markdown, {Key? key}) => FluffyHtml(
    markdown,
    key: key,
    format: const MarkdownFormat(),
    css: markdownCss,
  );

  @override
  String html(String markdown, {required bool gfm}) =>
      MarkdownHtml.of(markdown, gfm: gfm);
}
