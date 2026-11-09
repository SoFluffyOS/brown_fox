import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/fonts/font_clock.dart';
import 'package:path/path.dart' as p;

/// A clock the test moves, firing timers in order as it passes them.
final class _ManualClock implements FontClock {
  var _now = 0;
  final List<({int at, void Function() run, int id})> _timers = [];
  var _nextId = 0;

  @override
  int get nowMs => _now;

  @override
  void Function() after(int ms, void Function() run) {
    final id = _nextId++;
    _timers.add((at: _now + ms, run: run, id: id));
    return () => _timers.removeWhere((timer) => timer.id == id);
  }

  /// Moves the clock to [target] without running the timers due before
  /// it, as a script that holds the event loop does.
  void jump(int target) => _now = target;

  void advanceTo(int target) {
    while (true) {
      final due = _timers.where((timer) => timer.at <= target).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) break;
      final next = due.first;
      _timers.remove(next);
      // A timer overdue after a [jump] runs late, at the time it is now.
      if (next.at > _now) _now = next.at;
      next.run();
    }
    _now = target;
  }
}

/// The page's text for one font: not drawn, drawn in the fallback, or in the
/// font.
enum _Shown { invisible, fallback, font }

void main() {
  late Directory directory;
  late String entry;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_font_display');
    entry = p.join(directory.path, 'index.html');
    for (final name in [
      'one',
      'two',
      'three',
      'four',
      'five',
      'six',
      'seven',
    ]) {
      File(p.join(directory.path, '$name.woff2')).writeAsBytesSync(
        File('test/fixtures/inter-cyrillic.woff2').readAsBytesSync(),
      );
    }
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// Loads one page with a single face of [display] named `Probe`, whose file
  /// `one.woff2` arrives when the returned `arrive` is called.
  Future<
    ({
      PreviewSession session,
      FontResolver fonts,
      _ManualClock clock,
      void Function() arrive,
      _Shown Function() shown,
    })
  >
  open(
    String display, {
    bool preload = false,
    String file = 'one',
    String script = '',
  }) async {
    final clock = _ManualClock();
    final gate = Completer<void>();
    final fonts = FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    );
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: entry,
      fonts: fonts,
      fontClock: clock,
      fontLatency: (_) => gate.future,
    );
    final link = switch (preload) {
      true =>
        '<link rel="preload" as="font" type="font/woff2" crossorigin href="$file.woff2">',
      false => '',
    };
    session.reload(
      '<html><head>$link<style>@font-face { font-family: Probe; '
      'src: url($file.woff2) format("woff2"); font-display: $display } '
      'p { font-family: Probe, serif }</style></head>'
      '<body><p id="p">hello</p>$script</body></html>',
    );
    session.document.pump(400, 300);
    return (
      session: session,
      fonts: fonts,
      clock: clock,
      arrive: gate.complete,
      shown: () {
        final font = fonts.resolve('Probe, serif');
        return switch ((font.family?.startsWith('fx') ?? false, font.blocked)) {
          (true, _) => _Shown.font,
          (_, true) => _Shown.invisible,
          _ => _Shown.fallback,
        };
      },
    );
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('block waits three seconds with the text undrawn, then swaps', () async {
    final page = await open('block');
    expect(page.shown(), _Shown.invisible);
    page.clock.advanceTo(2900);
    expect(page.shown(), _Shown.invisible);
    page.clock.advanceTo(3100);
    expect(page.shown(), _Shown.fallback);
    page.arrive();
    await settle();
    expect(page.shown(), _Shown.font);
    page.session.dispose();
  });

  test('auto blocks for two seconds, as Chrome does', () async {
    final page = await open('auto');
    expect(page.shown(), _Shown.invisible);
    page.clock.advanceTo(1900);
    expect(page.shown(), _Shown.invisible);
    page.clock.advanceTo(2100);
    expect(page.shown(), _Shown.fallback);
    page.session.dispose();
  });

  test(
    'a block font that arrives in time is drawn without a fallback',
    () async {
      final page = await open('block');
      page.clock.advanceTo(400);
      page.arrive();
      await settle();
      expect(page.shown(), _Shown.font);
      page.session.dispose();
    },
  );

  test(
    'swap draws the fallback at once and the font whenever it comes',
    () async {
      final page = await open('swap');
      expect(page.shown(), _Shown.fallback);
      page.clock.advanceTo(9000);
      page.arrive();
      await settle();
      expect(page.shown(), _Shown.font);
      page.session.dispose();
    },
  );

  test(
    'fallback blocks 100 ms, swaps for three seconds, then gives up',
    () async {
      final early = await open('fallback');
      expect(early.shown(), _Shown.invisible);
      early.clock.advanceTo(150);
      expect(early.shown(), _Shown.fallback);
      early.clock.advanceTo(2500);
      early.arrive();
      await settle();
      expect(early.shown(), _Shown.font);
      early.session.dispose();

      final late = await open('fallback', file: 'two');
      late.clock.advanceTo(3200);
      late.arrive();
      await settle();
      expect(late.shown(), _Shown.fallback);
      late.session.dispose();
    },
  );

  test('optional uses a font a preload brought within 100 ms only', () async {
    final quick = await open('optional', preload: true, file: 'three');
    expect(quick.shown(), _Shown.fallback);
    quick.clock.advanceTo(60);
    quick.arrive();
    await settle();
    expect(quick.shown(), _Shown.font);
    quick.session.dispose();

    final slow = await open('optional', preload: true, file: 'four');
    slow.clock.advanceTo(300);
    slow.arrive();
    await settle();
    expect(slow.shown(), _Shown.fallback);
    slow.session.dispose();
  });

  test(
    'optional never uses a font nothing preloaded, even one that is quick',
    () async {
      final page = await open('optional', file: 'five');
      expect(page.shown(), _Shown.fallback);
      page.arrive();
      await settle();
      expect(page.shown(), _Shown.fallback);
      page.session.dispose();
    },
  );

  test(
    'optional uses a preloaded font that came while scripts held the page',
    () async {
      // Chrome uses an optional font that finished loading before the
      // document began rendering. A page whose scripts kept the event loop
      // busy past the font's 100 ms had not rendered: a preload that came
      // during them draws the text. Here the clock jumps three seconds with
      // the font's timer not run, as when a script blocks the loop.
      final first = await open('optional', preload: true, file: 'six');
      first.clock.jump(3000);
      first.arrive();
      await settle();
      first.clock.advanceTo(3000);
      expect(first.shown(), _Shown.font);
      first.session.dispose();

      // The timer that ran late gives the font a fresh 100 ms.
      final second = await open('optional', preload: true, file: 'seven');
      second.clock
        ..jump(3000)
        ..advanceTo(3000);
      second.clock.advanceTo(3060);
      second.arrive();
      await settle();
      expect(second.shown(), _Shown.font);
      second.session.dispose();
    },
  );

  test('a font that missed its period is there for the next page', () async {
    final first = await open('optional', preload: true, file: 'one');
    first.clock.advanceTo(500);
    first.arrive();
    await settle();
    expect(first.shown(), _Shown.fallback);
    first.session.dispose();
    final next = await open('optional', file: 'one');
    expect(next.shown(), _Shown.font);
    next.session.dispose();
  });

  test('document.fonts follows the loads of the page', () async {
    final page = await open(
      'swap',
      script:
          '<script>globalThis.log = []; '
          'document.fonts.ready.then(() => log.push("ready:" + document.fonts.status)); '
          'document.fonts.addEventListener("loadingdone", () => log.push("done")); '
          'globalThis.at = () => [document.fonts.status, ...[...document.fonts].map(f => f.family + ":" + f.status), document.fonts.check("20px Probe")].join();'
          '</script>',
    );
    final runtime = page.session.runtime;
    expect(runtime, isNotNull);
    if (runtime == null) return;
    String read(String source) {
      runtime.runScript('globalThis.out = $source');
      return '${runtime.vm.globalObject.lookup('out')}';
    }

    runtime.tick(const Duration(milliseconds: 10));
    expect(read('at()'), 'loading,Probe:loading,false');
    page.arrive();
    await settle();
    runtime.tick(const Duration(milliseconds: 20));
    expect(read('at()'), 'loaded,Probe:loaded,true');
    expect(read('log.join()'), 'ready:loaded,done');
    page.session.dispose();
  });

  test('the engine draws what Chrome draws', () async {
    final file = File('test/fixtures/font_display_chrome.json');
    if (!file.existsSync()) {
      markTestSkipped('no recording of Chrome');
      return;
    }
    final recorded =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final grid = (recorded['grid'] as List).cast<int>();
    final cases = (recorded['cases'] as Map<String, dynamic>);
    final failures = <String>[];
    var index = 0;
    for (final MapEntry(:key, :value) in cases.entries) {
      final [display, mode, delay] = key.split('/');
      final name = 'chrome${index++}';
      File(p.join(directory.path, '$name.woff2')).writeAsBytesSync(
        File(p.join(directory.path, 'one.woff2')).readAsBytesSync(),
      );
      final page = await open(display, preload: mode == 'preload', file: name);
      // Chrome's request began about 16 ms into the navigation.
      const requestAt = 16;
      var arrived = false;
      final seen = <String>[];
      for (final at in grid) {
        final engineAt = at - requestAt;
        if (!arrived && engineAt >= int.parse(delay)) {
          page.clock.advanceTo(int.parse(delay));
          page.arrive();
          arrived = true;
          await settle();
        }
        page.clock.advanceTo(engineAt);
        seen.add(page.shown().name);
      }
      final expected = (value as List).cast<String>();
      // Where Chrome's recording could not tell, the engine is not held to it.
      for (var at = 0; at < seen.length; at++) {
        if (expected[at] == 'unknown') seen[at] = 'unknown';
      }
      if (seen.join(',') != expected.join(',')) {
        failures.add('$key engine $seen, Chrome $expected');
      }
      page.session.dispose();
    }
    expect(failures, isEmpty);
  });
}
