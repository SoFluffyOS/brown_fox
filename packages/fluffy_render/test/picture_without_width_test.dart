import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page =
      '<table><tr><td id="cell"><img id="pic" src="s.gif" width="0" '
      'height="10">ab</td></tr></table>';

  test('a picture 0 wide with a height and no max-height asks for no '
      'width', () {
    final doc = layoutHtml(page);
    final picture = doc.byId('pic');
    expect(doc.layout.intrinsic.minContent(picture), 0);
    expect(doc.layout.intrinsic.maxContent(picture), 0);
    expect(doc.boxOf('pic').width, 0);
  });

  test('the text engine survives the paragraphs of such a cell leaving its '
      'paragraph cache', () async {
    final watchdog = await _killAfter(30);
    addTearDown(watchdog.kill);
    layoutHtml(page);
    // The text engine keeps the last 128 paragraphs it shaped; enough new
    // ones push the cell's out.
    for (var index = 0; index < 300; index++) {
      final builder = ui.ParagraphBuilder(ui.ParagraphStyle())
        ..addText('evicts $index');
      builder.build()
        ..layout(const ui.ParagraphConstraints(width: 100))
        ..dispose();
    }
  });
}

/// Ends this test process when it is still running after [seconds]: a loop
/// inside the text engine holds the isolate and every isolate beside it, so
/// neither the test's own timeout nor a timer can stop it.
Future<Process> _killAfter(int seconds) => Process.start('sh', [
  '-c',
  'sleep $seconds; echo "the text engine did not return in $seconds s" >&2; '
      'kill -KILL $pid',
]);
