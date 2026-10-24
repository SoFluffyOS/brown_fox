import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _url = 'https://site.example/page.html';

final class _NotFound implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async =>
      RemoteResponse(status: 404, bytes: Uint8List(0), url: url.toString());
}

// An interval of 100 ms and an animation frame loop that each log a line.
const _page = '''
<script>
  setInterval(() => console.log('tick'), 100);
  function frame() { console.log('frame'); requestAnimationFrame(frame); }
  requestAnimationFrame(frame);
</script>
<p>text</p>
''';

void main() {
  late RecordingPreviewHost host;
  late PreviewSession session;

  PreviewSession open() {
    host = RecordingPreviewHost();
    return PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _url,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _NotFound(),
    )..reload(_page, entryPath: _url);
  }

  int ticks() => host.consoleLines.where((line) => line == 'tick').length;
  int frames() => host.consoleLines.where((line) => line == 'frame').length;

  testWidgets('a hidden page runs its timers once a second, no frames', (
    tester,
  ) async {
    session = open();
    session.setPageVisible(visible: false);
    await tester.pump(const Duration(milliseconds: 3500));
    expect(ticks(), 3);
    expect(frames(), 0);
    session.dispose();
  });

  testWidgets('after five minutes out of sight it wakes once a minute', (
    tester,
  ) async {
    session = open();
    session.setPageVisible(visible: false);
    await tester.pump(BackgroundTimers.intensiveAfter);
    final atFive = ticks();
    expect(atFive, BackgroundTimers.intensiveAfter.inSeconds);
    await tester.pump(const Duration(minutes: 3));
    expect(ticks(), atFive + 3);
    session.dispose();
  });

  testWidgets('a hidden page without timers is never woken', (tester) async {
    session = open();
    session.reload('<p>no script</p>', entryPath: _url);
    session.setPageVisible(visible: false);
    await tester.pump(const Duration(seconds: 3));
    // A periodic wake would be left pending here and fail the test.
    session.dispose();
  });

  testWidgets('a timer set while hidden starts the wakes, the last one '
      'stops them', (tester) async {
    var hasWork = false;
    final wakes = <Duration>[];
    final timers = BackgroundTimers(
      wake: (hiddenFor) {
        wakes.add(hiddenFor);
        hasWork = wakes.length < 2;
      },
      hasWork: () => hasWork,
    );
    timers.hide();
    expect(timers.isRunning, isFalse);
    hasWork = true;
    timers.poke();
    expect(timers.isRunning, isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect(wakes, [const Duration(seconds: 1), const Duration(seconds: 2)]);
    expect(timers.isRunning, isFalse);
  });

  testWidgets('a page shown again is no longer woken in the background', (
    tester,
  ) async {
    session = open();
    session.setPageVisible(visible: false);
    await tester.pump(const Duration(seconds: 2));
    session.setPageVisible(visible: true);
    await tester.pump(const Duration(seconds: 5));
    expect(ticks(), 2);
    session.dispose();
  });
}
