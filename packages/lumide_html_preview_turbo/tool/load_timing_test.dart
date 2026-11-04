// Times the bad cases of loading with the default loader and with the turbo
// loader: a 1.5 MB page, scrolling while a throttled page loads, and a warm
// reload. Run through tool/load_timing.sh, which holds the bench lock and
// caps memory.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

/// A long article: sections of headings, paragraphs, lists and links.
String _page(int bytes) {
  final out = StringBuffer(
    '<!doctype html><html lang="en"><head><title>Long</title><style>'
    'body{font:16px/1.5 sans-serif;margin:0 auto;max-width:60em}'
    '.section{padding:8px;border-bottom:1px solid #ccc}'
    '.section h2{font-size:20px;margin:12px 0}'
    'p{margin:0 0 8px} li a{color:#06c} .note{background:#ffd;padding:4px}'
    '${List.generate(300, (index) => '.c$index{margin-left:${index % 7}px}').join()}'
    '</style></head><body>',
  );
  var index = 0;
  while (out.length < bytes) {
    out.write(
      '<div class="section c${index % 300}"><h2 id="s$index">Section $index</h2>'
      '<p>Lorem ipsum dolor sit amet, <a href="#s${index + 1}">consectetur</a> '
      'adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore '
      'magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation.</p>'
      '<ul><li><a href="#a">one</a></li><li><a href="#b">two</a></li></ul>'
      '<p class="note">Duis aute irure dolor in <b>reprehenderit</b> in '
      'voluptate velit esse cillum dolore eu fugiat nulla pariatur.</p></div>',
    );
    index++;
  }
  out.write('</body></html>');
  return out.toString();
}

/// The longest stretch this isolate was busy, seen as the longest gap
/// between ticks of a 1 ms timer.
final class _Stalls {
  final Stopwatch _clock = Stopwatch()..start();
  Timer? _timer;
  var _last = 0;
  var longest = 0;

  void start() {
    _last = _clock.elapsedMicroseconds;
    longest = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final now = _clock.elapsedMicroseconds;
      longest = math.max(longest, now - _last);
      _last = now;
    });
  }

  double stop() {
    _timer?.cancel();
    final now = _clock.elapsedMicroseconds;
    longest = math.max(longest, now - _last);
    return longest / 1000;
  }
}

Future<void> _until(bool Function() done, {int limitMs = 20000}) async {
  final clock = Stopwatch()..start();
  while (!done() && clock.elapsedMilliseconds < limitMs) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

String _ms(double value) => value.toStringAsFixed(1);

double _median(List<double> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final html = _page(1536 * 1024);
  final bytes = utf8.encode(html);
  late HtmlParseWorker parser;

  setUpAll(() async => parser = await HtmlParseWorker.spawn());
  tearDownAll(() => parser.close());

  PreviewSession open({required bool turbo, required bool sliced}) =>
      PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: '/tmp/long/index.html',
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        styleSlice: switch (sliced) {
          true => const Duration(milliseconds: 8),
          false => null,
        },
        scriptSlice: switch (sliced) {
          true => const Duration(milliseconds: 8),
          false => null,
        },
        loader: switch (turbo) {
          true => TurboPageLoader(parseWorker: parser),
          false => null,
        },
      );

  final configs = [
    (name: 'default', turbo: false, sliced: false),
    (name: 'default, sliced', turbo: false, sliced: true),
    (name: 'turbo, sliced', turbo: true, sliced: true),
  ];

  test('a 1.5 MB page', () async {
    print('page: ${(bytes.length / 1024).round()} KB');
    for (final config in configs) {
      final shown = <double>[];
      final stalls = <double>[];
      for (var run = 0; run < 6; run++) {
        final session = open(turbo: config.turbo, sliced: config.sliced);
        final blank = session.document;
        final watch = Stopwatch()..start();
        final stall = _Stalls()..start();
        session.reload(html);
        await _until(() => !identical(session.document, blank));
        session.document.pump(1280, 800, visibleBottom: 800);
        final at = watch.elapsedMicroseconds / 1000;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        final longest = stall.stop();
        session.dispose();
        if (run == 0) continue;
        shown.add(at);
        stalls.add(longest);
      }
      print(
        '1.5 MB page, ${config.name}: shown and laid out to the view in '
        '${_ms(_median(shown))} ms, longest main-thread block '
        '${_ms(_median(stalls))} ms',
      );
    }
  });

  test('scrolling while a throttled page loads', () async {
    // 64 KB every 20 ms: about 3 MB/s, the page takes half a second.
    const piece = 64 * 1024;
    for (final config in configs) {
      final firstShown = <double>[];
      final worstFrames = <double>[];
      final stalls = <double>[];
      for (var run = 0; run < 4; run++) {
        final session = open(turbo: config.turbo, sliced: config.sliced);
        final blank = session.document;
        final body = StreamController<List<int>>();
        final watch = Stopwatch()..start();
        final stall = _Stalls()..start();
        session.reloadStream(
          body.stream,
          decoder: Utf8ChunkDecoder.new,
          decodeWhole: (data) => utf8.decode(data, allowMalformed: true),
          entryPath: '/tmp/long/index.html',
        );
        var shownAt = -1.0;
        var worstFrame = 0.0;
        var scroll = 0.0;
        for (var at = 0; at < bytes.length; at += piece) {
          body.add(bytes.sublist(at, math.min(bytes.length, at + piece)));
          // A frame of scrolling every few milliseconds until the next piece.
          for (var frame = 0; frame < 3; frame++) {
            await Future<void>.delayed(const Duration(milliseconds: 6));
            final document = session.document;
            if (identical(document, blank)) continue;
            if (shownAt < 0) shownAt = watch.elapsedMicroseconds / 1000;
            scroll += 40;
            final frameClock = Stopwatch()..start();
            session.controller.scrollTo(scroll);
            document.pump(
              1280,
              800,
              visibleBottom: session.controller.scrollY + 800,
            );
            worstFrame = math.max(
              worstFrame,
              frameClock.elapsedMicroseconds / 1000,
            );
          }
        }
        await body.close();
        await _until(() => !identical(session.document, blank));
        if (shownAt < 0) shownAt = watch.elapsedMicroseconds / 1000;
        session.document.pump(1280, 800, visibleBottom: 800);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        final longest = stall.stop();
        session.dispose();
        if (run == 0) continue;
        firstShown.add(shownAt);
        worstFrames.add(worstFrame);
        stalls.add(longest);
      }
      print(
        'throttled page, ${config.name}: first shown at '
        '${_ms(_median(firstShown))} ms, worst scroll frame '
        '${_ms(_median(worstFrames))} ms, longest main-thread block '
        '${_ms(_median(stalls))} ms',
      );
    }
  });

  test('a warm reload', () async {
    final small = _page(150 * 1024);
    for (final page in [
      (name: '150 KB', html: small),
      (name: '1.5 MB', html: html),
    ]) {
      for (final config in configs) {
        final session = open(turbo: config.turbo, sliced: config.sliced);
        final times = <double>[];
        final stalls = <double>[];
        for (var run = 0; run < 8; run++) {
          final current = session.document;
          final watch = Stopwatch()..start();
          final stall = _Stalls()..start();
          session.reload(page.html);
          await _until(() => !identical(session.document, current));
          session.document.pump(1280, 800, visibleBottom: 800);
          final at = watch.elapsedMicroseconds / 1000;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          final longest = stall.stop();
          if (run < 2) continue;
          times.add(at);
          stalls.add(longest);
        }
        session.dispose();
        print(
          'warm reload ${page.name}, ${config.name}: '
          '${_ms(_median(times))} ms, longest main-thread block '
          '${_ms(_median(stalls))} ms',
        );
      }
    }
  });
}
