// Prepares and shows many small Markdown documents, as a chat shows its
// replies one document each, and prints what each stage costs:
//
//   ../../tool/mem_cap.sh flock -o ${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock \
//     flutter test tool/small_documents_bench_test.dart
//
// The engine stages are timed on FluffyDocument directly, per document:
// build (the document and its elements from the Markdown), sheets (the
// host's sheets read through the shared sheet cache), cascade, layout and
// first paint. The views are timed as a chat's lazy list shows them:
// opening, scrolling down through every reply, scrolling back up through
// replies shown before, and one reply streamed in token by token.
//
// SMALL_DOCS sets how many replies (default 200), SMALL_OUT a file the
// results are written to as one JSON object.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'small_documents.dart';

void main() {
  final count = int.tryParse(Platform.environment['SMALL_DOCS'] ?? '') ?? 200;
  final replies = chatReplies(count);
  final results = <String, Object>{};

  tearDownAll(() {
    final out = Platform.environment['SMALL_OUT'];
    if (out != null) File(out).writeAsStringSync(jsonEncode(results));
  });

  test('engine stages per document', () {
    final warm = chatReplies(20, seed: 7);
    for (final markdown in warm) {
      _stages(markdown);
    }
    final samples = [for (final markdown in replies) _stages(markdown)];
    final stages = <String, Object>{};
    for (final name in samples.first.keys) {
      final values = [for (final sample in samples) sample[name] ?? 0];
      stages[name] = _summary(values);
    }
    results['stages'] = stages;
    stdout.writeln('SMALL engine stages over ${replies.length} documents');
    for (final MapEntry(key: name, value: summary) in stages.entries) {
      stdout.writeln('SMALL   $name ${_line(summary as Map<String, double>)}');
    }
  });

  testWidgets('a chat list opens, scrolls down and back up', (tester) async {
    await _warmViews(tester);
    final controller = ScrollController();
    final open = Stopwatch()..start();
    await tester.pumpWidget(_chat(replies, controller));
    open.stop();
    final down = await _scrollThrough(tester, controller, down: true);
    final up = await _scrollThrough(tester, controller, down: false);
    final again = await _scrollThrough(tester, controller, down: true);
    results['open_ms'] = open.elapsedMicroseconds / 1000;
    results['scroll_down'] = _summary(down);
    results['scroll_up'] = _summary(up);
    results['scroll_down_again'] = _summary(again);
    stdout
      ..writeln('SMALL open ${_fixed(open.elapsedMicroseconds / 1000)} ms')
      ..writeln('SMALL scroll down, frames: ${_line(_summary(down))}')
      ..writeln('SMALL scroll up (shown before): ${_line(_summary(up))}')
      ..writeln('SMALL scroll down again: ${_line(_summary(again))}');
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a reply streams in token by token', (tester) async {
    await _warmViews(tester);
    final reply = replies.where((text) => text.length > 600).first;
    final tokens = [
      for (var start = 0; start < reply.length; start += 4)
        reply.substring(0, (start + 4).clamp(0, reply.length)),
    ];
    final streamed = ValueNotifier('');
    await tester.pumpWidget(
      _frame(
        SingleChildScrollView(
          child: ValueListenableBuilder(
            valueListenable: streamed,
            builder: (context, text, _) => _view(text),
          ),
        ),
      ),
    );
    final times = <double>[];
    for (final text in tokens) {
      final clock = Stopwatch()..start();
      streamed.value = text;
      await tester.pump();
      times.add(clock.elapsedMicroseconds / 1000);
    }
    results['stream'] = _summary(times);
    stdout.writeln(
      'SMALL stream ${tokens.length} updates: ${_line(_summary(times))}',
    );
    await tester.pumpWidget(const SizedBox());
  });
}

const _width = 360.0;
const _height = 800.0;

const _format = MarkdownFormat(rawHtml: false);
const _textStyle = TextStyle(
  fontSize: 15,
  height: 1.4,
  color: Color(0xFF202020),
);

/// Times each stage of preparing and showing [markdown], in milliseconds.
Map<String, double> _stages(String markdown) {
  double ms(Stopwatch clock) => clock.elapsedMicroseconds / 1000;
  final fonts = HtmlDocumentView.sharedFonts;
  final sheets = [TextStyleSheet.of(_textStyle), chatStyleSheet];

  final build = Stopwatch()..start();
  final document = FluffyDocument(
    fonts: fonts,
    styleOnDemand: false,
    capacity: (markdown.length ~/ 12).clamp(64, 1024),
    atoms: HtmlDocumentView.sharedAtoms,
    stylePool: HtmlDocumentView.sharedStyles,
    textStyles: HtmlDocumentView.textStylesFor(fonts),
  );
  document.extraSheets.addAll(sheets);
  document.build(_format.newBuilder(), markdown);
  build.stop();

  final sheetClock = Stopwatch()..start();
  for (final css in sheets) {
    document.styles.parseSheet(css);
  }
  sheetClock.stop();

  final style = Stopwatch()..start();
  document.applyStyles();
  style.stop();

  final layout = Stopwatch()..start();
  document.pump(_width, _height);
  layout.stop();

  final paint = Stopwatch()..start();
  final painter = HtmlPainter(document, showScrollbars: false);
  final recorder = ui.PictureRecorder();
  painter.paint(
    ui.Canvas(recorder),
    ui.Rect.fromLTWH(0, 0, _width, document.layout.documentHeight),
    scrollY: 0,
  );
  final picture = recorder.endRecording();
  paint.stop();

  picture.dispose();
  painter.dispose();
  document.dispose();
  // The cascade's clock includes the sheets, read again through the cache.
  return {
    'build': ms(build),
    'sheets': ms(sheetClock),
    'cascade': ms(style) - ms(sheetClock),
    'layout': ms(layout),
    'paint': ms(paint),
    'total': ms(build) + ms(style) + ms(layout) + ms(paint),
  };
}

/// Shows a few replies once, so the views' code is compiled and the shared
/// styles exist before anything is timed.
Future<void> _warmViews(WidgetTester tester) async {
  final controller = ScrollController();
  await tester.pumpWidget(_chat(chatReplies(30, seed: 11), controller));
  await _scrollThrough(tester, controller, down: true);
  controller.dispose();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

/// Jumps through the list a third of the screen at a time and times each
/// frame, in milliseconds.
Future<List<double>> _scrollThrough(
  WidgetTester tester,
  ScrollController controller, {
  required bool down,
}) async {
  final times = <double>[];
  const step = _height / 3;
  while (true) {
    final position = controller.position;
    final target = switch (down) {
      true => position.pixels + step,
      false => position.pixels - step,
    };
    final done = switch (down) {
      true => position.pixels >= position.maxScrollExtent,
      false => position.pixels <= 0,
    };
    if (done) break;
    final clock = Stopwatch()..start();
    controller.jumpTo(target.clamp(0, position.maxScrollExtent));
    await tester.pump();
    times.add(clock.elapsedMicroseconds / 1000);
  }
  // Lets the views at rest let their documents go, as a second goes by.
  await tester.pump(const Duration(seconds: 2));
  return times;
}

Widget _view(String markdown) => HtmlDocumentView(
  html: markdown,
  format: _format,
  styleSheet: chatStyleSheet,
  textStyle: _textStyle,
  slotBuilder: _slots,
);

/// Code drawn by a widget, as a chat draws it.
HtmlSlot? _slots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(
    Text(element.text, style: const TextStyle(fontFamily: 'monospace')),
  ),
  _ => null,
};

Widget _chat(List<String> replies, ScrollController controller) => _frame(
  ListView.builder(
    controller: controller,
    itemCount: replies.length,
    itemBuilder: (context, index) => Padding(
      padding: const EdgeInsets.all(8),
      child: _view(replies[index]),
    ),
  ),
);

Widget _frame(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(_width, _height)),
    child: DefaultTextStyle(
      style: _textStyle,
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => Center(
              child: SizedBox(
                width: _width,
                height: _height,
                child: SelectableRegion(
                  selectionControls: emptyTextSelectionControls,
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

Map<String, double> _summary(List<double> values) {
  final sorted = [...values]..sort();
  double at(double share) => sorted[((sorted.length - 1) * share).round()];
  return {
    'count': sorted.length.toDouble(),
    'p50': at(.5),
    'p90': at(.9),
    'max': sorted.last,
    'total': sorted.fold(0, (sum, value) => sum + value),
  };
}

String _fixed(double value) => value.toStringAsFixed(3);

String _line(Map<String, double> summary) =>
    'n ${summary['count']?.round()} p50 ${_fixed(summary['p50'] ?? 0)} '
    'p90 ${_fixed(summary['p90'] ?? 0)} max ${_fixed(summary['max'] ?? 0)} '
    'total ${_fixed(summary['total'] ?? 0)} ms';
