// Times what a document view's content widths cost: the intrinsic width a
// parent such as IntrinsicWidth reads, and a layout with `fitContent`
// against one that fills its width, for a chat message, a chat of 200 of
// them and a long Markdown page.
//
//   ../../tool/mem_cap.sh flock -o ${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock \
//     flutter test tool/document_width_bench_test.dart
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _format = MarkdownFormat();

/// A chat message of a few paragraphs, with inline code, a link, a list
/// and a hard break; [salt] makes each one differ from the others.
String _message(int salt) =>
    'Sure, here is what changed in run $salt. The `render_html_document` '
    'view now reports its widths, so a bubble can hug its text.  \n'
    'See [the notes](https://example.com/notes/$salt) for details.\n\n'
    '- the max-content width is the widest line\n'
    '- the min-content width is the longest word\n\n'
    'Let me know if `fitContent` should be the default for chat bubbles, '
    'or whether we keep filling the column as before.\n';

/// A long Markdown page: [sections] headings, paragraphs, lists and code.
String _page(int sections) => [
  for (var index = 0; index < sections; index++)
    '## Section $index\n\n'
        'Paragraph $index has some text with `inline code` and a '
        '[link](https://example.com/$index), long enough to wrap in a '
        'column of a chat or a preview pane, and **bold** words too.\n\n'
        '- item one of $index\n- item two of $index\n\n'
        '```\nfinal value$index = compute($index);\n```\n',
].join('\n');

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: child,
        ),
      ),
    ),
  ),
);

Widget _view(String text, {bool fit = false, Key? key}) => HtmlDocumentView(
  key: key,
  html: text,
  format: _format,
  fitContent: fit,
);

String _micros(List<int> samples) {
  final sorted = [...samples]..sort();
  final median = sorted[sorted.length ~/ 2];
  return 'median ${median}us, best ${sorted.first}us, '
      'worst ${sorted.last}us (${samples.length} runs)';
}

void main() {
  testWidgets('a chat message', timeout: Timeout.none, (tester) async {
    RenderHtmlDocument render() =>
        tester.renderObject<RenderHtmlDocument>(find.byType(HtmlDocumentView));

    // The intrinsic width read again with nothing changed.
    await tester.pumpWidget(_host(IntrinsicWidth(child: _view(_message(0)))));
    final cached = <int>[];
    for (var run = 0; run < 50; run++) {
      render().markNeedsLayout();
      final clock = Stopwatch()..start();
      render().getMaxIntrinsicWidth(double.infinity);
      cached.add(clock.elapsedMicroseconds);
      await tester.pump();
    }
    // ignore: avoid_print
    print('intrinsic width, unchanged: ${_micros(cached)}');

    // After an edit, as each update of a streamed reply makes.
    final edited = <int>[];
    for (var run = 1; run <= 50; run++) {
      render().source.update('${_message(0)}\nand $run more');
      final clock = Stopwatch()..start();
      render().getMaxIntrinsicWidth(double.infinity);
      edited.add(clock.elapsedMicroseconds);
      await tester.pump();
    }
    // ignore: avoid_print
    print('intrinsic width after an edit: ${_micros(edited)}');

    // A message let go of at rest, made again to be measured.
    final released = <int>[];
    for (var run = 0; run < 50; run++) {
      await tester.pumpWidget(
        _host(_view(_message(1000 + run), key: ValueKey(run))),
      );
      final view = render();
      expect(view.source.isLoaded, isFalse);
      final clock = Stopwatch()..start();
      view.getMaxIntrinsicWidth(double.infinity);
      released.add(clock.elapsedMicroseconds);
    }
    // ignore: avoid_print
    print('intrinsic width of a page let go of: ${_micros(released)}');

    // A new view each time: fill against fit-content, cold (text never
    // shaped before) and warm (the same text again).
    for (final fit in [false, true]) {
      final cold = <int>[];
      final warm = <int>[];
      for (var run = 0; run < 40; run++) {
        final text = _message(fit.hashCode * 100000 + run);
        for (final samples in [cold, warm]) {
          final clock = Stopwatch()..start();
          await tester.pumpWidget(
            _host(_view(text, fit: fit, key: UniqueKey())),
          );
          samples.add(clock.elapsedMicroseconds);
        }
      }
      final name = switch (fit) {
        true => 'fit-content',
        false => 'fill',
      };
      // ignore: avoid_print
      print('$name layout of a message, cold: ${_micros(cold.sublist(5))}');
      // ignore: avoid_print
      print('$name layout of a message, warm: ${_micros(warm.sublist(5))}');
    }
  });

  testWidgets('a chat of 200 messages', timeout: Timeout.none, (
    tester,
  ) async {
    for (final round in [0, 1, 2]) {
      for (final fit in [false, true]) {
        final clock = Stopwatch()..start();
        await tester.pumpWidget(
          _host(
            SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var index = 0; index < 200; index++)
                    _view(
                      _message(round * 1000 + index + fit.hashCode),
                      fit: fit,
                      key: ValueKey((round, fit, index)),
                    ),
                ],
              ),
            ),
          ),
        );
        final name = switch (fit) {
          true => 'fit-content',
          false => 'fill',
        };
        // ignore: avoid_print
        print(
          'round $round, 200 messages, $name: '
          '${clock.elapsedMilliseconds} ms',
        );
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('a long Markdown page', timeout: Timeout.none, (
    tester,
  ) async {
    final text = _page(400);
    RenderHtmlDocument render() =>
        tester.renderObject<RenderHtmlDocument>(find.byType(HtmlDocumentView));
    await tester.pumpWidget(_host(SingleChildScrollView(child: _view(text))));
    final first = Stopwatch()..start();
    render().getMaxIntrinsicWidth(double.infinity);
    first.stop();
    // ignore: avoid_print
    print(
      'long page (${text.length} chars), first intrinsic width: '
      '${first.elapsedMicroseconds}us',
    );
    final edited = <int>[];
    for (var run = 1; run <= 20; run++) {
      render().source.update('$text\nand $run more');
      final clock = Stopwatch()..start();
      render().getMaxIntrinsicWidth(double.infinity);
      edited.add(clock.elapsedMicroseconds);
      await tester.pump();
    }
    // ignore: avoid_print
    print('long page, intrinsic width after an edit: ${_micros(edited)}');
    for (final fit in [false, true]) {
      final samples = <int>[];
      for (var run = 0; run < 5; run++) {
        final clock = Stopwatch()..start();
        await tester.pumpWidget(
          _host(
            SingleChildScrollView(
              child: _view(text, fit: fit, key: UniqueKey()),
            ),
          ),
        );
        samples.add(clock.elapsedMicroseconds);
      }
      final name = switch (fit) {
        true => 'fit-content',
        false => 'fill',
      };
      // ignore: avoid_print
      print('long page, new view, $name: ${_micros(samples)}');
    }
  });
}
