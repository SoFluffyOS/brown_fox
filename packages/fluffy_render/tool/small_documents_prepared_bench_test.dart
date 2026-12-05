// The chat list of small_documents_bench_test.dart with replies its host
// prepares and keeps (PreparedDocument), timed the same way: opening,
// scrolling down through every reply, back up through replies shown
// before, and one reply streamed in token by token.
//
//   ../../tool/mem_cap.sh flock -o ${XDG_RUNTIME_DIR:-/tmp}/brownfox-bench.lock \
//     flutter test tool/small_documents_prepared_bench_test.dart
//
// SMALL_DOCS sets how many replies (default 200), SMALL_OUT a file the
// results are written to as one JSON object, SMALL_IDLE=1 prepares the
// replies just past the list's end while idle.
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'small_documents.dart';

void main() {
  final count = int.tryParse(Platform.environment['SMALL_DOCS'] ?? '') ?? 200;
  final replies = chatReplies(count);
  final results = <String, Object>{};
  // With SMALL_IDLE=1 the replies just past the list's end are prepared
  // while the app idles between frames (DocumentPreparer).
  final ahead = Platform.environment['SMALL_IDLE'] == '1';

  tearDownAll(() {
    final out = Platform.environment['SMALL_OUT'];
    if (out != null) File(out).writeAsStringSync(jsonEncode(results));
  });

  testWidgets('a chat list of prepared replies opens, scrolls down and back '
      'up', (tester) async {
    final warm = _Replies(chatReplies(30, seed: 11));
    await warmViews(tester, warm.view);
    warm.dispose();
    final kept = _Replies(replies);
    final preparer = DocumentPreparer();
    Future<void> idle() async {
      kept.prepareAhead(preparer);
      await tester.pump(Duration.zero);
    }

    if (ahead) await idle();
    final controller = ScrollController();
    final open = Stopwatch()..start();
    await tester.pumpWidget(chatList(replies.length, kept.row, controller));
    open.stop();
    final down = await scrollThrough(
      tester,
      controller,
      down: true,
      idle: switch (ahead) {
        true => idle,
        false => null,
      },
    );
    preparer.dispose();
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
    kept.dispose();
  });

  testWidgets('a prepared reply streams in token by token', (tester) async {
    final warm = _Replies(chatReplies(30, seed: 11));
    await warmViews(tester, warm.view);
    warm.dispose();
    final reply = replies.where((text) => text.length > 600).first;
    final tokens = [
      for (var start = 0; start < reply.length; start += 4)
        reply.substring(0, (start + 4).clamp(0, reply.length)),
    ];
    final document = _prepared('');
    final streamed = ValueNotifier(0);
    await tester.pumpWidget(
      chatFrame(
        SingleChildScrollView(
          child: ValueListenableBuilder(
            valueListenable: streamed,
            builder: (context, _, _) => HtmlDocumentView.prepared(
              document,
              slotBuilder: chatSlots,
            ),
          ),
        ),
      ),
    );
    final times = <double>[];
    for (final text in tokens) {
      final clock = Stopwatch()..start();
      document.update(text);
      streamed.value++;
      await tester.pump();
      times.add(clock.elapsedMicroseconds / 1000);
    }
    results['stream'] = benchSummary(times);
    stdout.writeln(
      'SMALL stream ${tokens.length} updates: ${benchLine(benchSummary(times))}',
    );
    await tester.pumpWidget(const SizedBox());
    document.dispose();
  });
}

PreparedDocument _prepared(String markdown) => PreparedDocument(
  text: markdown,
  format: benchFormat,
  styleSheet: chatStyleSheet,
  textStyle: benchTextStyle,
);

/// The replies a chat keeps prepared, each made when its row is first
/// built.
final class _Replies {
  _Replies(this.texts);

  final List<String> texts;
  final Map<int, PreparedDocument> _kept = {};
  final Map<String, PreparedDocument> _byText = {};

  /// The last row built.
  var _last = -1;

  /// How many replies past the last row built are prepared ahead.
  static const int _ahead = 6;

  /// The width of a reply in the list, inside its padding.
  static const double _width = benchWidth - 16;

  Widget row(int index) {
    if (index > _last) _last = index;
    return HtmlDocumentView.prepared(
      _documentAt(index),
      slotBuilder: chatSlots,
    );
  }

  PreparedDocument _documentAt(int index) =>
      _kept[index] ??= _prepared(texts[index]);

  /// Hands [preparer] the replies just past the last row built that are
  /// not made yet.
  void prepareAhead(DocumentPreparer preparer) {
    final end = (_last + 1 + _ahead).clamp(0, texts.length);
    for (var index = _last + 1; index < end; index++) {
      if (_kept.containsKey(index)) continue;
      preparer.add(
        _documentAt(index),
        width: _width,
        viewportHeight: benchHeight,
      );
    }
  }

  Widget view(String markdown) => HtmlDocumentView.prepared(
    _byText[markdown] ??= _prepared(markdown),
    slotBuilder: chatSlots,
  );

  void dispose() {
    for (final document in [..._kept.values, ..._byText.values]) {
      document.dispose();
    }
  }
}
