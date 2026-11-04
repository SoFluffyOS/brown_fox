import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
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
}
