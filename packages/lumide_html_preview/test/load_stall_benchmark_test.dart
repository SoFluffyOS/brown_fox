import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// The front page of nodejs.org (MIT, nodejs/nodejs.org) as saved for the
/// visual corpus: 530 KB of markup, 15 scripts and 5 sheets, its text
/// files by name.
Map<String, String> _page() {
  final packed = File('test/fixtures/nodejs_page.json.gz').readAsBytesSync();
  final files = jsonDecode(utf8.decode(gzip.decode(packed)));
  if (files is! Map<String, Object?>) throw StateError('not a page');
  return {
    for (final MapEntry(:key, :value) in files.entries)
      if (value is String) key: value,
  };
}

const _origin = 'https://nodejs.test/';

/// Answers the page's files as a server does; the rest are not there.
final class _Files implements RemoteFetcher {
  _Files(this.files);

  final Map<String, String> files;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    final text = files[url.path.replaceFirst('/', '')];
    if (text == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    final type = switch (url.path.endsWith('.css')) {
      true => 'text/css',
      false => 'text/javascript',
    };
    return RemoteResponse(
      status: 200,
      bytes: utf8.encode(text),
      url: address,
      headers: {'content-type': type},
    );
  }
}

/// Loads the page as a browser tab with the default loader does and
/// returns the longest stretch the isolate was held, in milliseconds: the
/// longest gap between the ticks of a 1 ms timer, from the request until
/// the load settled and its frames ran. A frame is laid out and painted
/// every 16.7 ms when the page asks for one.
Future<double> _longestBlock(Map<String, String> files) async {
  const slice = Duration(milliseconds: 8);
  final session = PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: '${_origin}index.html',
    remote: _Files(files),
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    styleSlice: slice,
    scriptSlice: slice,
  );
  session.document.pump(1280, 800);
  var settled = false;
  session.onLoadMilestone = (milestone) {
    if (milestone == LoadMilestone.settled) settled = true;
  };
  final clock = Stopwatch()..start();
  var last = 0;
  var longest = 0;
  final ticks = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final now = clock.elapsedMicroseconds;
    longest = math.max(longest, now - last);
    last = now;
  });
  FluffyDocument? shown;
  var wanted = true;
  void want() => wanted = true;
  final frames = Timer.periodic(const Duration(microseconds: 16667), (_) {
    final document = session.document;
    if (!identical(document, shown)) {
      shown = document;
      document.addListener(want);
      wanted = true;
    }
    if (!wanted || document.isDisposed) return;
    document.pump(1280, 800, visibleBottom: 800);
    wanted = document.restyleLeft;
    final recorder = ui.PictureRecorder();
    HtmlPainter(
      document,
    ).paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 1280, 800));
    recorder.endRecording().dispose();
    document.markPainted();
  });
  session.reloadBytes(
    utf8.encode(files['index.html'] ?? ''),
    (bytes) => utf8.decode(bytes, allowMalformed: true),
  );
  while (!settled && clock.elapsedMilliseconds < 20000) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  await Future<void>.delayed(const Duration(milliseconds: 200));
  ticks.cancel();
  frames.cancel();
  session.dispose();
  expect(settled, isTrue, reason: 'the load settles');
  return longest / 1000;
}

/// Guards how long loading a large real page holds the main isolate with
/// the default loader, which parses, compiles and lays out on it: the
/// cascade before the page is shown reads its sheets and files their rules
/// a slice at a time, scripts run in slices and the first frame lays out
/// the view. tool/stall_probe.sh measures the same over the visual corpus.
/// The threshold is far above a warm load's, so it fails only when a part
/// of the load runs unbounded again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'loading nodejs.org holds the main isolate under 250 ms at a time',
    () async {
      final files = _page();
      for (var run = 0; run < 3; run++) {
        await _longestBlock(files);
      }
      var best = double.infinity;
      for (var run = 0; run < 4; run++) {
        best = math.min(best, await _longestBlock(files));
      }
      // ignore: avoid_print
      print('nodejs.org longest block: ${best.toStringAsFixed(1)} ms');
      expect(best, lessThan(250));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
