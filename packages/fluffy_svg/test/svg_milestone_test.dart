import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The best of [runs] timings of [work], each run doing it [times] times,
/// per time, in milliseconds, after a warm-up run.
double best(void Function() work, {int runs = 7, int times = 20}) {
  for (var index = 0; index < times; index++) {
    work();
  }
  var fastest = double.infinity;
  for (var run = 0; run < runs; run++) {
    final clock = Stopwatch()..start();
    for (var index = 0; index < times; index++) {
      work();
    }
    final each = clock.elapsedMicroseconds / 1000 / times;
    if (each < fastest) fastest = each;
  }
  return fastest;
}

/// Parses [source] and draws it once, which records it.
void drawOnce(String source) {
  final image = SvgImage.parse(source);
  final recorder = ui.PictureRecorder();
  image?.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 48, 48));
  recorder.endRecording().dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final icon = File('test/data/icon.svg').readAsStringSync();
  final badge = File('test/data/badge.svg').readAsStringSync();

  // Budgets are about ten times what this machine takes, so a slower
  // machine passes and a change that makes the work grow fails.
  test('parsing and drawing a file icon takes under 1 ms', () {
    final millis = best(() => drawOnce(icon));
    expect(millis, lessThan(1), reason: 'icon $millis ms');
  });

  test('parsing and drawing a badge takes under 5 ms', () {
    final millis = best(() => drawOnce(badge));
    expect(millis, lessThan(5), reason: 'badge $millis ms');
  });

  test('200 cached icons are recorded without rasterizing, under 0.5 ms', () {
    final image = SvgImage.parse(icon);
    if (image == null) fail('no icon');
    final cache = SvgRasterCache();
    final paint = ui.Paint()
      ..colorFilter = const ui.ColorFilter.mode(
        ui.Color(0xFF6A9FB5),
        ui.BlendMode.srcIn,
      );
    void frame() {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      for (var index = 0; index < 200; index++) {
        final raster = cache.rasterOf(image, 48, 48);
        if (raster == null) continue;
        canvas.drawImageRect(
          raster,
          const ui.Rect.fromLTWH(0, 0, 48, 48),
          ui.Rect.fromLTWH(index * 2.0, 0, 24, 24),
          paint,
        );
      }
      recorder.endRecording().dispose();
    }

    final millis = best(frame);
    expect(cache.misses, 1);
    expect(millis, lessThan(0.5), reason: '200 icons $millis ms');
    cache.clear();
  });

  test('an illustration is drawn by replaying what was recorded right after '
      'it was parsed: the flag of Mexico, under 0.5 ms', () async {
    final flag = File(
      'tool/corpus/illustrations/flag_mexico.svg',
    ).readAsStringSync();
    var fastest = double.infinity;
    for (var run = 0; run < 8; run++) {
      final image = SvgImage.parse(flag);
      if (image == null) fail('no picture');
      await Future<void>.microtask(() {});
      final clock = Stopwatch()..start();
      final recorder = ui.PictureRecorder();
      image.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 400, 400));
      recorder.endRecording().dispose();
      clock.stop();
      final millis = clock.elapsedMicroseconds / 1000;
      if (run > 1 && millis < fastest) fastest = millis;
    }
    expect(fastest, lessThan(0.5), reason: 'first draw $fastest ms');
  });

  test('the flag of Brazil, whose stars are 54 copies drawn by <use>, is '
      'parsed and recorded in under 4 ms', () {
    final flag = File(
      'tool/corpus/illustrations/flag_brazil.svg',
    ).readAsStringSync();
    final millis = best(() => drawOnce(flag), times: 10);
    expect(millis, lessThan(4), reason: 'Brazil $millis ms');
  });

  test('a badge whose text shadow a filter blurs is drawn by replaying what '
      'was recorded right after it was parsed, under 0.2 ms', () async {
    var fastest = double.infinity;
    for (var run = 0; run < 8; run++) {
      final image = SvgImage.parse(badge);
      if (image == null) fail('no picture');
      await Future<void>.microtask(() {});
      expect(image.isRecorded, isTrue);
      final clock = Stopwatch()..start();
      final recorder = ui.PictureRecorder();
      image.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 90, 20));
      recorder.endRecording().dispose();
      clock.stop();
      final millis = clock.elapsedMicroseconds / 1000;
      if (run > 1 && millis < fastest) fastest = millis;
    }
    expect(fastest, lessThan(0.2), reason: 'first draw $fastest ms');
  });

  test('the 280 KB flag of Ecuador is parsed and recorded under 40 ms', () {
    final flag = File(
      'tool/corpus/illustrations/flag_ecuador.svg',
    ).readAsStringSync();
    final millis = best(() => drawOnce(flag), runs: 3, times: 2);
    expect(millis, lessThan(40), reason: 'Ecuador $millis ms');
  });

  testWidgets('a grid of 200 cached icons, each in a layer between device '
      'pixels, rasterizes in under 0.8 of the time of the same icons as '
      'vectors', (tester) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<double> rasterMillis({required bool rasterize}) async {
      FluffySvg.clearCaches();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: const ValueKey('grid'),
              child: Wrap(
                children: [
                  for (var index = 0; index < 200; index++)
                    Padding(
                      padding: const EdgeInsets.all(3.3),
                      child: RepaintBoundary(
                        child: FluffySvg.string(
                          icon,
                          width: 24,
                          height: 24,
                          rasterize: rasterize,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() => SvgRasterCache.shared.settled);
      await tester.pump();
      final grid = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('grid')),
      );
      var fastest = double.infinity;
      for (var run = 0; run < 12; run++) {
        final clock = Stopwatch()..start();
        final image = await tester.runAsync(
          () => grid.toImage(pixelRatio: 2),
        );
        clock.stop();
        image?.dispose();
        final millis = clock.elapsedMicroseconds / 1000;
        if (run > 1 && millis < fastest) fastest = millis;
      }
      return fastest;
    }

    await rasterMillis(rasterize: false);
    final vectors = await rasterMillis(rasterize: false);
    final cached = await rasterMillis(rasterize: true);
    expect(
      cached,
      lessThan(vectors * 0.8),
      reason: 'cached $cached ms, vectors $vectors ms',
    );
    FluffySvg.clearCaches();
  });
}
