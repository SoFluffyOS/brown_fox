// Times frames of a scrolled list of 200 file icons drawn four ways:
// flutter_svg pictures, IconData-like glyphs, fluffy_svg vectors and
// fluffy_svg's raster cache. Each frame records the list at a new scroll
// offset and rasterizes it (flutter_tester rasterizes on the CPU), so a
// frame's time is its UI work plus its raster work. Run it through
// tool/icon_bench.sh, which holds the bench lock and caps memory.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart' as fsvg;
import 'package:flutter_test/flutter_test.dart';

const int iconCount = 200;
const double iconSize = 24;
const double ratio = 2;
const int columns = 10;
const int frames = 30;
const int runs = 5;
const ui.Color tint = ui.Color(0xFF6A9FB5);

typedef DrawIcon = void Function(ui.Canvas canvas, int index, ui.Rect box);

Future<(double, double)> frameMillis(DrawIcon draw) async {
  const width = columns * (iconSize + 8);
  const height = (iconCount / columns) * (iconSize + 8);
  var best = double.infinity;
  var bestRecord = double.infinity;
  for (var run = 0; run < runs; run++) {
    final clock = Stopwatch()..start();
    final recording = Stopwatch();
    for (var frame = 0; frame < frames; frame++) {
      final scroll = frame * 7.3;
      recording.start();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(ratio);
      for (var index = 0; index < iconCount; index++) {
        final left = (index % columns) * (iconSize + 8) + 4;
        final top = (index ~/ columns) * (iconSize + 8) + 4 - scroll % 32;
        draw(canvas, index, ui.Rect.fromLTWH(left, top, iconSize, iconSize));
      }
      final picture = recorder.endRecording();
      recording.stop();
      final image = await picture.toImage(
        (width * ratio).round(),
        (height * ratio).round(),
      );
      image.dispose();
      picture.dispose();
    }
    final total = clock.elapsedMicroseconds / 1000 / frames;
    final record = recording.elapsedMicroseconds / 1000 / frames;
    if (total < best) best = total;
    if (record < bestRecord) bestRecord = record;
  }
  return (best, bestRecord);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('icon list frames', () async {
    final dir = Directory('tool/corpus/lumide_icons');
    final files = [
      for (final entity in dir.listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.svg')) entity,
    ]..sort((a, b) => a.path.compareTo(b.path));
    final texts = [
      for (var index = 0; index < iconCount; index++)
        files[index % files.length].readAsStringSync(),
    ];
    const filter = ui.ColorFilter.mode(tint, ui.BlendMode.srcIn);

    final fluffy = [for (final text in texts) SvgCache.shared.parse(text)];
    final pictures = SvgPictureCache.shared;
    final rasters = SvgRasterCache.shared;

    final flutterPictures = <String, fsvg.PictureInfo>{};
    for (final text in texts) {
      if (flutterPictures.containsKey(text)) continue;
      flutterPictures[text] = await fsvg.vg.loadPicture(
        fsvg.SvgStringLoader(text),
        null,
      );
    }

    final glyphs = [
      for (var index = 0; index < iconCount; index++)
        TextPainter(
          text: TextSpan(
            text: String.fromCharCode(0xE000 + index % 101),
            style: const TextStyle(fontSize: iconSize, color: tint),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];

    final results = <String, (double, double)>{};
    results['flutter_svg'] = await frameMillis((canvas, index, box) {
      final info = flutterPictures[texts[index]];
      if (info == null) return;
      canvas
        ..save()
        ..saveLayer(box, ui.Paint()..colorFilter = filter)
        ..translate(box.left, box.top)
        ..scale(box.width / info.size.width, box.height / info.size.height)
        ..drawPicture(info.picture)
        ..restore()
        ..restore();
    });
    results['IconData glyphs'] = await frameMillis((canvas, index, box) {
      glyphs[index].paint(canvas, box.topLeft);
    });
    results['fluffy_svg vector'] = await frameMillis((canvas, index, box) {
      final image = fluffy[index];
      if (image == null) return;
      canvas
        ..saveLayer(box, ui.Paint()..colorFilter = filter)
        ..translate(box.left, box.top)
        ..drawPicture(pictures.pictureOf(image, box.width, box.height))
        ..translate(-box.left, -box.top)
        ..restore();
    });
    // As the widget draws the bitmaps: once rasterized ahead of time, one
    // bitmap pixel to a device pixel.
    for (final image in fluffy) {
      if (image == null) continue;
      final pixels = (iconSize * ratio).round();
      rasters.rasterOf(image, pixels, pixels);
    }
    await rasters.settled;
    final paint = ui.Paint()
      ..colorFilter = filter
      ..filterQuality = ui.FilterQuality.none
      ..isAntiAlias = false;
    results['fluffy_svg raster'] = await frameMillis((canvas, index, box) {
      final image = fluffy[index];
      if (image == null) return;
      final pixels = (iconSize * ratio).round();
      final raster = rasters.rasterOf(image, pixels, pixels);
      if (raster == null) return;
      final left = (box.left * ratio).roundToDouble() / ratio;
      final top = (box.top * ratio).roundToDouble() / ratio;
      canvas.drawImageRect(
        raster,
        ui.Rect.fromLTWH(0, 0, pixels.toDouble(), pixels.toDouble()),
        ui.Rect.fromLTWH(left, top, box.width, box.height),
        paint,
      );
    });
    // One atlas texture holding every bitmap, drawn by one drawAtlas call
    // per frame, each sprite tinted by its color.
    final pixels = (iconSize * ratio).round();
    final unique = <SvgImage>[
      for (final image in fluffy.toSet()) ?image,
    ];
    final slot = <SvgImage, int>{
      for (var index = 0; index < unique.length; index++) unique[index]: index,
    };
    const atlasColumns = 16;
    final atlasRecorder = ui.PictureRecorder();
    final atlasCanvas = ui.Canvas(atlasRecorder);
    for (var index = 0; index < unique.length; index++) {
      final raster = rasters.rasterOf(unique[index], pixels, pixels);
      if (raster == null) continue;
      atlasCanvas.drawImage(
        raster,
        ui.Offset(
          (index % atlasColumns) * pixels.toDouble(),
          (index ~/ atlasColumns) * pixels.toDouble(),
        ),
        ui.Paint(),
      );
    }
    final atlas = atlasRecorder.endRecording().toImageSync(
      atlasColumns * pixels,
      ((unique.length + atlasColumns - 1) ~/ atlasColumns) * pixels,
    );
    final batch = <(ui.RSTransform, ui.Rect)>[];
    results['fluffy_svg atlas'] = await frameMillis((canvas, index, box) {
      final image = fluffy[index];
      if (image == null) return;
      final at = slot[image] ?? 0;
      batch.add((
        ui.RSTransform(
          1 / ratio,
          0,
          (box.left * ratio).roundToDouble() / ratio,
          (box.top * ratio).roundToDouble() / ratio,
        ),
        ui.Rect.fromLTWH(
          (at % atlasColumns) * pixels.toDouble(),
          (at ~/ atlasColumns) * pixels.toDouble(),
          pixels.toDouble(),
          pixels.toDouble(),
        ),
      ));
      if (index != iconCount - 1) return;
      canvas.drawAtlas(
        atlas,
        [for (final item in batch) item.$1],
        [for (final item in batch) item.$2],
        [for (final _ in batch) tint],
        ui.BlendMode.srcIn,
        null,
        ui.Paint(),
      );
      batch.clear();
    });
    for (final MapEntry(:key, :value) in results.entries) {
      stdout.writeln(
        'BENCH ${key.padRight(20)} frame ${value.$1.toStringAsFixed(3)} ms '
        '(recording ${value.$2.toStringAsFixed(3)} ms)',
      );
    }
    stdout.writeln(
      'BENCH raster cache ${rasters.length} bitmaps, '
      '${(rasters.bytes / 1024).toStringAsFixed(0)} KiB',
    );
  }, timeout: const Timeout(Duration(minutes: 10)));
}
