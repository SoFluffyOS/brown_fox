import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a box no number wide reaches the text engine as a finite one, so the '
      "engine's paragraph cache can let its paragraph go", () async {
    final watchdog = await _killAfter(30);
    addTearDown(watchdog.kill);
    final doc = layoutHtml('<p id="p">a</p>');
    final engine = doc.layout;
    final script =
        ParagraphScript(
            engine.text,
            engine.style(doc.byId('p')),
            ellipsis: false,
            strut: true,
          )
          ..addText('before ')
          ..addPlaceholder(
            double.nan,
            double.infinity,
            baselineOffset: double.negativeInfinity,
          )
          ..addText(' after');
    final paragraph = script.build()
      ..layout(const ui.ParagraphConstraints(width: 100));
    final placeholder = paragraph.getBoxesForPlaceholders().single.toRect();
    paragraph.dispose();
    // The text engine keeps the last 128 paragraphs it shaped; enough new
    // ones push this one out, and a key that is no number never matches
    // itself, so letting it go would search for it forever.
    _shapeMany(300);
    expect(placeholder.isFinite, isTrue);
  });
}

void _shapeMany(int count) {
  for (var index = 0; index < count; index++) {
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle())
      ..addText('evicts $index');
    builder.build()
      ..layout(const ui.ParagraphConstraints(width: 100))
      ..dispose();
  }
}

/// Ends this test process when it is still running after [seconds]: a loop
/// inside the text engine holds the isolate and every isolate beside it, so
/// neither the test's own timeout nor a timer can stop it.
Future<Process> _killAfter(int seconds) => Process.start('sh', [
  '-c',
  'sleep $seconds; echo "the text engine did not return in $seconds s" >&2; '
      'kill -KILL $pid',
]);
