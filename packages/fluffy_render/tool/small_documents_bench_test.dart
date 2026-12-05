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
      stages[name] = benchSummary(values);
    }
    results['stages'] = stages;
    stdout.writeln('SMALL engine stages over ${replies.length} documents');
    for (final MapEntry(key: name, value: summary) in stages.entries) {
      stdout.writeln(
        'SMALL   $name ${benchLine(summary as Map<String, double>)}',
      );
    }
  });

  testWidgets('a chat list opens, scrolls down and back up', (tester) async {
    await warmViews(tester, _view);
    final controller = ScrollController();
    final open = Stopwatch()..start();
    await tester.pumpWidget(
      chatList(replies.length, (index) => _view(replies[index]), controller),
    );
    open.stop();
    final down = await scrollThrough(tester, controller, down: true);
    final up = await scrollThrough(tester, controller, down: false);
    final again = await scrollThrough(tester, controller, down: true);
    results['open_ms'] = open.elapsedMicroseconds / 1000;
    results['scroll_down'] = benchSummary(down);
    results['scroll_up'] = benchSummary(up);
    results['scroll_down_again'] = benchSummary(again);
    stdout
      ..writeln('SMALL open ${benchFixed(open.elapsedMicroseconds / 1000)} ms')
      ..writeln('SMALL scroll down, frames: ${benchLine(benchSummary(down))}')
      ..writeln(
        'SMALL scroll up (shown before): ${benchLine(benchSummary(up))}',
      )
      ..writeln('SMALL scroll down again: ${benchLine(benchSummary(again))}');
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a reply streams in token by token', (tester) async {
    await warmViews(tester, _view);
    final reply = replies.where((text) => text.length > 600).first;
    final tokens = [
      for (var start = 0; start < reply.length; start += 4)
        reply.substring(0, (start + 4).clamp(0, reply.length)),
    ];
    final streamed = ValueNotifier('');
    await tester.pumpWidget(
      chatFrame(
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
    results['stream'] = benchSummary(times);
    stdout.writeln(
      'SMALL stream ${tokens.length} updates: ${benchLine(benchSummary(times))}',
    );
    await tester.pumpWidget(const SizedBox());
  });
}

/// Times each stage of preparing and showing [markdown], in milliseconds.
Map<String, double> _stages(String markdown) {
  double ms(Stopwatch clock) => clock.elapsedMicroseconds / 1000;
  final fonts = HtmlDocumentView.sharedFonts;
  final sheets = [TextStyleSheet.of(benchTextStyle), chatStyleSheet];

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
  document.build(benchFormat.newBuilder(), markdown);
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
  document.pump(benchWidth, benchHeight);
  layout.stop();

  final paint = Stopwatch()..start();
  final painter = HtmlPainter(document, showScrollbars: false);
  final recorder = ui.PictureRecorder();
  painter.paint(
    ui.Canvas(recorder),
    ui.Rect.fromLTWH(0, 0, benchWidth, document.layout.documentHeight),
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

Widget _view(String markdown) => HtmlDocumentView(
  html: markdown,
  format: benchFormat,
  styleSheet: chatStyleSheet,
  textStyle: benchTextStyle,
  slotBuilder: chatSlots,
);
