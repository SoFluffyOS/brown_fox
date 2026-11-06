import 'dart:math' as math;

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// About 20 KB of Markdown: sections of headings, paragraphs with marks,
/// lists and quotes.
String _document() {
  final buffer = StringBuffer();
  for (var section = 0; buffer.length < 20 * 1024; section++) {
    buffer
      ..writeln('## Section $section')
      ..writeln()
      ..writeln(
        'Some *emphasis* and **strong** text with `code` and a '
        '[link](https://example.com/$section) in paragraph $section, '
        'long enough to wrap over a few lines of the page.',
      )
      ..writeln()
      ..writeln('- first item of $section')
      ..writeln('- second item with *marks*')
      ..writeln('  - nested item')
      ..writeln()
      ..writeln('> A quote in section $section.')
      ..writeln();
  }
  return buffer.toString();
}

class _Host extends StatefulWidget {
  const _Host(this.markdown);

  final String markdown;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String markdown = widget.markdown;
  late final editing = DocumentEditing(onChange: _changed, blinks: false);
  final controller = HtmlDocumentController();

  void _changed(SourceChange change) =>
      setState(() => markdown = change.applyTo(markdown));

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
        child: SingleChildScrollView(
          child: HtmlDocumentView(
            html: markdown,
            format: const MarkdownFormat(),
            controller: controller,
            editing: editing,
          ),
        ),
      ),
    ),
  );
}

/// The work counters a keystroke moves.
typedef _Work = ({
  int styled,
  int blocks,
  int runs,
  int paragraphs,
  int bands,
});

_Work _workOf(RenderHtmlDocument view) {
  final document = view.document;
  final layout = document.layout;
  return (
    styled: document.styles.stats.nodesStyled,
    blocks: layout.blocksLaidOut,
    runs: layout.runsLaidOut,
    paragraphs: layout.inline.paragraphsBuilt,
    bands: view.bandsRecorded,
  );
}

void main() {
  testWidgets('a keystroke in a 20 KB document styles, lays out and records '
      'again only its paragraph, and repaints in a few milliseconds', (
    tester,
  ) async {
    final markdown = _document();
    await tester.pumpWidget(_Host(markdown));
    final state = tester.state<_HostState>(find.byType(_Host));
    final view = tester.allRenderObjects.whereType<RenderHtmlDocument>().single;
    // The caret in a paragraph in the middle of the document.
    final middle = markdown.indexOf('paragraph ${markdown.length ~/ 900}');
    state.controller
      ..focusEditor()
      ..selectSource((base: middle, extent: middle));
    await tester.pump();

    Future<void> keystroke(String text) async {
      final (:base, :extent) =
          state.controller.editSelection ?? (base: middle, extent: middle);
      state.controller.editSource(ReplaceText(base, extent, text));
      await tester.pump();
    }

    for (var warm = 0; warm < 20; warm++) {
      await keystroke('x');
    }
    // What a keystroke redoes is counted, not timed, so a loaded machine
    // cannot fail it: a word typed restyles a few nodes, lays out its
    // paragraph and the blocks holding it, and records the one band of the
    // page it stands in. Without the in-place patch a keystroke restyles
    // 813 nodes, lays out 524 blocks and records 22 of the page's 30 bands
    // (19.7 ms); recording every band again (4.25 ms) records 30.
    const counted = 10;
    final before = _workOf(view);
    for (var stroke = 0; stroke < counted; stroke++) {
      await keystroke(switch (stroke.isEven) {
        true => 'y',
        false => ' ',
      });
    }
    final after = _workOf(view);
    final work = (
      styled: (after.styled - before.styled) / counted,
      blocks: (after.blocks - before.blocks) / counted,
      runs: (after.runs - before.runs) / counted,
      paragraphs: (after.paragraphs - before.paragraphs) / counted,
      bands: (after.bands - before.bands) / counted,
    );
    // ignore: avoid_print
    print('keystroke work: $work, ${view.bandCount} bands');
    expect(view.bandCount, greaterThan(20));
    expect(work.bands, lessThanOrEqualTo(2));
    expect(work.paragraphs, lessThanOrEqualTo(2));
    expect(work.runs, lessThanOrEqualTo(2));
    expect(work.blocks, lessThanOrEqualTo(8));
    expect(work.styled, lessThanOrEqualTo(16));

    // The time, held to twice the 4 ms budget, is a backstop for what the
    // counters do not see; rounds stop once one is within the budget. Each
    // keystroke is timed on its own and a round judged by its quickest
    // quarter, the best of a few rounds a moment apart: quiet runs give 3.0
    // to 3.6 ms, a machine loaded by other suites 4.1 to 5.1 at times, and
    // a keystroke that lays the page out again 19.7.
    const strokes = 50;
    var quickQuarter = double.infinity;
    var quickest = double.infinity;
    for (var round = 0; round < 4 && quickQuarter >= 4; round++) {
      if (round > 0) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
      }
      final times = <double>[];
      for (var stroke = 0; stroke < strokes; stroke++) {
        final watch = Stopwatch()..start();
        await keystroke('y');
        times.add(watch.elapsedMicroseconds / 1000);
      }
      times.sort();
      quickQuarter = math.min(quickQuarter, times[strokes ~/ 4]);
      quickest = math.min(quickest, times.first);
    }
    // ignore: avoid_print
    print(
      'keystroke to repaint: ${quickQuarter.toStringAsFixed(3)} ms '
      '(quickest ${quickest.toStringAsFixed(3)}; ${markdown.length} chars)',
    );
    expect(state.markdown.length, greaterThan(markdown.length));
    expect(quickQuarter, lessThan(8));
  });
}
