import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

import 'streamed_markdown.dart';

final ValueNotifier<String> _markup = ValueNotifier('');

HtmlSlot? _slots(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(Text(element.text)),
  'input' => const HtmlSlot.inline(SizedBox(width: 8, height: 8)),
  _ => null,
};

/// A chat's reply: selectable, in a scroll view, following [_markup].
Widget _chat() => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(700, 900)),
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => SingleChildScrollView(
              child: SelectableRegion(
                selectionControls: emptyTextSelectionControls,
                child: ValueListenableBuilder(
                  valueListenable: _markup,
                  builder: (context, html, child) =>
                      HtmlDocumentView(html: html, slotBuilder: _slots),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// The markup of [head] followed by a paragraph that grows from 3 KB a few
/// words at a time, one step per update.
List<String> _updates(String head, int count) {
  final words = StringBuffer();
  var index = 0;
  while (words.length < 3000 + count * 16) {
    words.write('word${index++ % 97} ');
  }
  final text = words.toString();
  return [
    for (var step = 0; step < count; step++)
      md.markdownToHtml(
        '$head\n\n${text.substring(0, 3000 + step * 16)}',
        extensionSet: md.ExtensionSet.gitHubFlavored,
      ),
  ];
}

/// The best average milliseconds an update takes, over rounds of updates.
Future<double> _updateMs(WidgetTester tester, String head) async {
  const warm = 30;
  const rounds = 5;
  const perRound = 20;
  final updates = _updates(head, warm + rounds * perRound);
  _markup.value = updates.first;
  await tester.pumpWidget(_chat());
  for (var step = 1; step < warm; step++) {
    _markup.value = updates[step];
    await tester.pump();
  }
  var best = double.infinity;
  for (var round = 0; round < rounds; round++) {
    final clock = Stopwatch()..start();
    for (var step = 0; step < perRound; step++) {
      _markup.value = updates[warm + round * perRound + step];
      await tester.pump();
    }
    final ms = clock.elapsedMicroseconds / perRound / 1000;
    if (ms < best) best = ms;
  }
  await tester.pumpWidget(const SizedBox());
  return best;
}

void main() {
  testWidgets(
    'an update to a long streamed reply costs what its tail '
    'does, well under 4 ms for a 3 KB tail',
    semanticsEnabled: false,
    (
      tester,
    ) async {
      final long = List.filled(30, streamedReply).join('\n');
      final short = await _updateMs(tester, '');
      final longMs = await _updateMs(tester, long);
      // ignore: avoid_print
      print(
        'stream update: ${longMs.toStringAsFixed(3)} ms after '
        '${(long.length / 1024).toStringAsFixed(0)} KB of Markdown, '
        '${short.toStringAsFixed(3)} ms alone',
      );
      expect(longMs, lessThan(4));
      expect(longMs, lessThan(short * 2 + 0.5));
    },
  );
}
