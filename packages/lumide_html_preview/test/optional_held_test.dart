import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/src/fonts/font_clock.dart';
import 'package:lumide_html_preview/src/fonts/page_fonts.dart';

/// A clock the test sets, whose timers run only when [runDue] is called,
/// late when the clock has passed them, as after a held event loop.
final class _Clock implements FontClock {
  @override
  int nowMs = 0;

  final List<({int at, void Function() run})> _timers = [];

  @override
  void Function() after(int ms, void Function() run) {
    final timer = (at: nowMs + ms, run: run);
    _timers.add(timer);
    return () => _timers.remove(timer);
  }

  void runDue() {
    final due = [
      for (final timer in _timers)
        if (timer.at <= nowMs) timer,
    ];
    for (final timer in due) {
      _timers.remove(timer);
      timer.run();
    }
  }
}

// Chrome uses a preloaded `optional` font that finished loading before the
// document began rendering. A page that parsed and ran its scripts for
// three seconds after its preloads began is first styled, and drawn, only
// then: recipetineats' Lora and Raleway, preloaded in its head and served
// 300 ms late, draw its headings and text in Chrome, and were given up on
// here when the page first asked for them, 100 ms having long passed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const face = FontFaceRule(
    family: 'Held',
    sources: [FontSource('held.woff2', 'woff2')],
    display: FontDisplay.optional,
  );

  Future<bool> shown({required String namespace, required bool drawn}) async {
    final clock = _Clock();
    final file = Completer<Uint8List?>();
    final fonts = PageFonts(
      resolver: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
      clock: clock,
      namespace: () => namespace,
      addressOf: (reference) => reference,
      fetch: (_) => file.future,
      changed: () {},
    )..preload('held.woff2');
    clock.nowMs = 3000;
    if (drawn) fonts.pageDrawn();
    fonts.start([face]);
    file.complete(
      File('test/fixtures/inter-cyrillic.woff2').readAsBytesSync(),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final load = fonts.loadOf(face);
    fonts.dispose();
    return load?.isShown ?? false;
  }

  test(
    'a preloaded optional font has its 100 ms from the first styling',
    () async {
      expect(await shown(namespace: 'fxheldA', drawn: false), isTrue);
    },
  );

  test('not once the page was drawn', () async {
    expect(await shown(namespace: 'fxheldB', drawn: true), isFalse);
  });

  test('a timer run late after the page was drawn gives the font up', () async {
    // Once the page has drawn, Chrome never swaps an optional font in, even
    // when a script later holds the event loop past the font's 100 ms.
    final clock = _Clock();
    final file = Completer<Uint8List?>();
    final fonts = PageFonts(
      resolver: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
      clock: clock,
      namespace: () => 'fxheldC',
      addressOf: (reference) => reference,
      fetch: (_) => file.future,
      changed: () {},
    )..preload('held.woff2');
    fonts
      ..start([face])
      ..pageDrawn();
    clock
      ..nowMs = 3000
      ..runDue();
    file.complete(
      File('test/fixtures/inter-cyrillic.woff2').readAsBytesSync(),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final load = fonts.loadOf(face);
    fonts.dispose();
    expect(load?.isShown, isFalse);
  });
}
