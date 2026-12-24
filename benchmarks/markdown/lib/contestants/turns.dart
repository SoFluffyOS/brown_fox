import 'package:bench_harness/bench_harness.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_bench/markdown_contestant.dart';
import 'package:turns/markdown.dart';

class Turns extends MarkdownContestant {
  const Turns();

  @override
  String get label => 'turns';

  @override
  List<String> get packages => const ['turns', 'flutter_markdown_plus'];

  @override
  String get note =>
      "Has a parser but doesn't draw Markdown: `flutter_markdown_plus` draws "
      'each of its segments, and the widget of a finished one is kept, as its '
      'documentation suggests.';

  @override
  void parse(String markdown) => _read(MarkdownSession().update(markdown));

  @override
  void Function(String soFar) startStream() {
    final session = MarkdownSession();
    return (soFar) => _read(session.update(soFar, streaming: true));
  }

  /// Segments are parsed when first read.
  static void _read(MarkdownDocument document) {
    for (final segment in document.stable) {
      if (!segment.isParsed) keep(segment.nodes.length);
    }
    keep(document.pending?.nodes.length ?? 0);
  }

  @override
  Widget view(String markdown, {Key? key}) => _TurnsView(markdown, key: key);

  @override
  String html(String markdown, {required bool gfm}) {
    final extensions = switch (gfm) {
      true => md.ExtensionSet.gitHubFlavored,
      false => md.ExtensionSet.commonMark,
    };
    final document = MarkdownSession(
      parse: (source) => md.Document(extensionSet: extensions).parse(source),
    ).update(markdown);
    return [
      for (final segment in [...document.stable, ?document.pending])
        md.renderToHtml(segment.nodes),
    ].join('\n');
  }
}

class _TurnsView extends StatefulWidget {
  const _TurnsView(this.markdown, {super.key});

  final String markdown;

  @override
  State<_TurnsView> createState() => _TurnsViewState();
}

class _TurnsViewState extends State<_TurnsView> {
  final MarkdownSession _session = MarkdownSession();
  final Map<MarkdownSegment, Widget> _finished = {};

  @override
  Widget build(BuildContext context) {
    final document = _session.update(widget.markdown, streaming: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final segment in document.stable)
          _finished[segment] ??= _block(segment, segment.source),
        if (document.pending case final pending?)
          _block(pending, completeMarkdown(pending.source)),
      ],
    );
  }

  static Widget _block(MarkdownSegment segment, String source) => Padding(
    key: ValueKey(segment.id),
    padding: const EdgeInsets.only(bottom: 8),
    child: MarkdownBody(data: source),
  );
}
