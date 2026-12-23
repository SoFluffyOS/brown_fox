// The Dart side of tool/svg_compare.sh: draws every case of the manifest
// svg_chrome.mjs wrote with fluffy_svg, flutter_svg and jovial_svg at the
// size Chrome drew it, and scores each against Chrome's picture.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart' as fsvg;
import 'package:flutter_test/flutter_test.dart';
import 'package:jovial_svg/jovial_svg.dart' as jovial;

/// A pixel differs when the grey of its difference is over this, as
/// lumide_html_preview's compare.sh counts it.
const int threshold = 48;

final class Case {
  Case(Map<String, Object?> json)
    : group = json['group'] as String? ?? '',
      name = json['name'] as String? ?? '',
      file = json['file'] as String? ?? '',
      png = json['png'] as String? ?? '',
      width = (json['width'] as num? ?? 1).toInt(),
      height = (json['height'] as num? ?? 1).toInt(),
      document = json['document'] == true,
      page = ui.Color(
        0xFF000000 | int.parse(json['page'] as String? ?? 'ffffff', radix: 16),
      );

  final String group;
  final String name;
  final String file;
  final String png;
  final int width;
  final int height;

  /// Whether Chrome opened it as a document, loading the files its
  /// `<image>` elements name, rather than as an `<img>`.
  final bool document;

  /// The color of the page Chrome drew it on.
  final ui.Color page;

  String get id => '$group/$name';

  /// The feature area: the group, and for the resvg suite its two folders.
  String get area {
    if (group != 'resvg') return group;
    final parts = name.split('/');
    return 'resvg/${parts.take(math.min(2, parts.length - 1)).join('/')}';
  }
}

Future<Uint8List> pixelsOf(ui.Image image) async {
  final data = await image.toByteData();
  return data?.buffer.asUint8List() ?? Uint8List(0);
}

Future<ui.Image> draw(
  int width,
  int height,
  void Function(ui.Canvas) paint, {
  ui.Color page = const ui.Color(0xFFFFFFFF),
}) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = page,
  );
  try {
    paint(canvas);
  } on Object {
    // A renderer that throws drew nothing more.
  }
  return recorder.endRecording().toImage(width, height);
}

/// The share of pixels of [a] that differ from [b], in percent.
double differing(Uint8List a, Uint8List b, int count) {
  if (a.length < count * 4 || b.length < count * 4) return 100;
  var changed = 0;
  for (var pixel = 0; pixel < count; pixel++) {
    final at = pixel * 4;
    final red = (a[at] - b[at]).abs();
    final green = (a[at + 1] - b[at + 1]).abs();
    final blue = (a[at + 2] - b[at + 2]).abs();
    final grey = (red * 299 + green * 587 + blue * 114) ~/ 1000;
    if (grey > threshold) changed++;
  }
  return 100 * changed / count;
}

/// Loads the system font of every family the corpus names under that name,
/// when fontconfig has that family, so flutter_svg and jovial_svg find
/// the fonts Chrome draws with; fluffy_svg picks its own as Chrome does.
Future<void> loadNamedFamilies(List<Case> cases) async {
  final names = <String>{'sans-serif', 'serif', 'monospace'};
  final pattern = RegExp(r'''font-family\s*[=:]\s*["']?([^"';>]+)''');
  for (final entry in cases) {
    final text = readSvg(entry.file);
    for (final match in pattern.allMatches(text)) {
      for (final raw in (match.group(1) ?? '').split(',')) {
        final name = raw.trim().replaceAll(RegExp('["\']'), '');
        if (name.isNotEmpty && name.length < 40) names.add(name);
      }
    }
  }
  for (final name in names) {
    final result = Process.runSync('fc-match', [
      '-f',
      '%{family}\n%{file}',
      name,
    ]);
    final lines = '${result.stdout}'.split('\n');
    if (lines.length < 2) continue;
    final generic = {'sans-serif', 'serif', 'monospace'}.contains(name);
    final families = lines[0].toLowerCase().split(',');
    if (!generic && !families.contains(name.toLowerCase())) continue;
    final file = File(lines[1]);
    if (!file.existsSync()) continue;
    final loader = FontLoader(name)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}

/// Parses [text] with jovial_svg (`which` 0) or flutter_svg (1) in an
/// isolate of its own; parsers that never finish on a case (jovial_svg on a
/// gradient whose href loops) are told apart so the run goes on.
Future<void> _parseAlone((SendPort, String, int) message) async {
  final (port, text, which) = message;
  try {
    switch (which) {
      case 0:
        jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
      default:
        await fsvg.SvgStringLoader(text).loadBytes(null);
    }
  } on Object {
    // A parser that throws finishes; the main isolate scores it.
  }
  port.send(true);
}

Future<bool> finishes(String text, int which) async {
  final port = ReceivePort();
  final isolate = await Isolate.spawn(_parseAlone, (
    port.sendPort,
    text,
    which,
  ));
  final done = await port.first.timeout(
    const Duration(seconds: 10),
    onTimeout: () => false,
  );
  isolate.kill(priority: Isolate.immediate);
  port.close();
  return done == true;
}

String readSvg(String path) => decodeSvgBytes(File(path).readAsBytesSync());

Future<void> savePng(ui.Image image, String path) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) return;
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(data.buffer.asUint8List());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('svg compare', () async {
    final out = Platform.environment['SVG_COMPARE_OUT'] ?? '';
    final filter = Platform.environment['SVG_COMPARE_FILTER'] ?? '';
    final manifest =
        jsonDecode(
              File('$out/manifest.json').readAsStringSync(),
            )
            as List<Object?>;
    final cases = [
      for (final item in manifest)
        if (item is Map<String, Object?>)
          if (Case(item) case final entry
              when entry.id.contains(filter) && File(entry.png).existsSync())
            entry,
    ];
    await loadNamedFamilies(cases);
    // Whether the other parsers finish on each case, worked out once in
    // isolates of their own, eight at a time, and kept.
    final verdictFile = File('$out/finishes.json');
    final verdicts = <String, bool>{
      if (verdictFile.existsSync())
        for (final MapEntry(:key, :value)
            in (jsonDecode(verdictFile.readAsStringSync())
                    as Map<String, Object?>)
                .entries)
          key: value == true,
    };
    final unknown = [
      for (final entry in cases)
        for (final which in [0, 1])
          if (!verdicts.containsKey('${entry.file}#$which'))
            (entry.file, which),
    ];
    for (var start = 0; start < unknown.length; start += 8) {
      final batch = unknown.skip(start).take(8).toList();
      final answers = await Future.wait([
        for (final (file, which) in batch) finishes(readSvg(file), which),
      ]);
      for (var index = 0; index < batch.length; index++) {
        verdicts['${batch[index].$1}#${batch[index].$2}'] = answers[index];
      }
    }
    verdictFile.writeAsStringSync(jsonEncode(verdicts));
    final recording = File(
      '../lumide_html_preview/tool/fonts/fontconfig.txt.gz',
    ).readAsBytesSync();
    final resolver = FontResolver()
      ..usePlatformFonts(
        PlatformFonts(
          FontconfigCatalog(
            FontconfigSnapshot.parse(utf8.decode(gzip.decode(recording))),
            defaultLang: 'en-us',
          ),
          SystemFontLoader(read: (path) => File(path).readAsBytesSync()),
        ),
      );
    final fonts = resolver.svg;

    // The pixel filter primitives' shaders, before anything is drawn.
    await SvgFilterShaders.load();
    final parsed = <String, SvgImage?>{};
    for (final entry in cases) {
      final text = readSvg(entry.file);
      try {
        final image = SvgImage.parse(text, fonts: fonts);
        parsed[entry.id] = image;
        // Opened as a document, it loads the files beside it, as fluffy_svg
        // does when a host gives it a fetcher.
        final folder = File(entry.file).parent.uri;
        await image?.loadImages(
          fetch: switch (entry.document) {
            true => (href) async {
              final file = File.fromUri(folder.resolve(href));
              if (!file.existsSync()) return null;
              return file.readAsBytesSync();
            },
            false => null,
          },
        );
      } on Object {
        parsed[entry.id] = null;
      }
    }
    // The faces text needs load when it is first drawn; draw once and wait.
    for (final entry in cases) {
      final image = parsed[entry.id];
      if (image == null) continue;
      (await draw(entry.width, entry.height, (canvas) {
        image.paint(
          canvas,
          ui.Rect.fromLTWH(0, 0, entry.width * 1.0, entry.height * 1.0),
        );
      })).dispose();
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));

    final results = <Map<String, Object?>>[];
    final clocks = {
      for (final name in ['chrome', 'fluffy', 'save', 'flutter_svg', 'jovial'])
        name: Stopwatch(),
    };
    for (final entry in cases) {
      final caseClock = Stopwatch()..start();
      final count = entry.width * entry.height;
      final target = ui.Rect.fromLTWH(
        0,
        0,
        entry.width.toDouble(),
        entry.height.toDouble(),
      );
      clocks['chrome']?.start();
      final codec = await ui.instantiateImageCodec(
        File(entry.png).readAsBytesSync(),
      );
      final chromeImage = (await codec.getNextFrame()).image;
      final chrome = await pixelsOf(chromeImage);
      chromeImage.dispose();
      codec.dispose();
      clocks['chrome']?.stop();
      clocks['fluffy']?.start();

      final fluffyImage = await draw(entry.width, entry.height, (canvas) {
        parsed[entry.id]?.paint(canvas, target);
      }, page: entry.page);
      final fluffy = differing(await pixelsOf(fluffyImage), chrome, count);
      await savePng(
        fluffyImage,
        '$out/${entry.group}/${entry.name}.fluffy.png',
      );
      fluffyImage.dispose();
      clocks['save']?.stop();
      clocks['flutter_svg']?.start();

      final text = readSvg(entry.file);
      var flutterSvg = 100.0;
      final flutterSvgFinishes = verdicts['${entry.file}#1'] ?? true;
      final jovialFinishes = verdicts['${entry.file}#0'] ?? true;
      try {
        if (!flutterSvgFinishes) throw StateError('never finishes');
        final info = await fsvg.vg.loadPicture(
          fsvg.SvgStringLoader(text),
          null,
        );
        final image = await draw(entry.width, entry.height, (canvas) {
          if (info.size.width > 0 && info.size.height > 0) {
            canvas.scale(
              entry.width / info.size.width,
              entry.height / info.size.height,
            );
          }
          canvas.drawPicture(info.picture);
        }, page: entry.page);
        flutterSvg = differing(await pixelsOf(image), chrome, count);
        await savePng(
          image,
          '$out/${entry.group}/${entry.name}.flutter_svg.png',
        );
        image.dispose();
        info.picture.dispose();
      } on Object {
        flutterSvg = 100;
      }

      clocks['flutter_svg']?.stop();
      clocks['jovial']?.start();
      var jovialSvg = 100.0;
      try {
        if (!jovialFinishes) throw StateError('never finishes');
        final si = jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
        await si.prepareImages();
        final image = await draw(entry.width, entry.height, (canvas) {
          final viewport = si.viewport;
          if (viewport.width > 0 && viewport.height > 0) {
            canvas.scale(
              entry.width / viewport.width,
              entry.height / viewport.height,
            );
            canvas.translate(-viewport.left, -viewport.top);
          }
          si.paint(canvas);
        }, page: entry.page);
        jovialSvg = differing(await pixelsOf(image), chrome, count);
        await savePng(image, '$out/${entry.group}/${entry.name}.jovial.png');
        image.dispose();
        si.unprepareImages();
      } on Object {
        jovialSvg = 100;
      }
      clocks['jovial']?.stop();
      if (caseClock.elapsedMilliseconds > 500) {
        stdout.writeln(
          'SVG slow ${entry.id} ${caseClock.elapsedMilliseconds}ms',
        );
      }
      results.add({
        'id': entry.id,
        'area': entry.area,
        'fluffy': fluffy,
        'flutter_svg': flutterSvg,
        'jovial_svg': jovialSvg,
      });
    }

    final report = StringBuffer();
    String row(String label, Iterable<Map<String, Object?>> rows) {
      final list = rows.toList();
      double mean(String key) =>
          list.fold(0.0, (sum, item) => sum + (item[key] as double? ?? 0)) /
          math.max(1, list.length);
      int close(String key) =>
          list.where((item) => (item[key] as double? ?? 100) < 1).length;
      return '${label.padRight(44)} n=${list.length.toString().padLeft(4)}  '
          'fluffy ${mean('fluffy').toStringAsFixed(2).padLeft(6)}% '
          '(${close('fluffy')} <1%)  '
          'flutter_svg ${mean('flutter_svg').toStringAsFixed(2).padLeft(6)}% '
          '(${close('flutter_svg')} <1%)  '
          'jovial ${mean('jovial_svg').toStringAsFixed(2).padLeft(6)}% '
          '(${close('jovial_svg')} <1%)';
    }

    final areas = <String>{for (final item in results) item['area'] as String};
    final tops = <String>{
      for (final area in areas) area.split('/').take(2).join('/'),
    };
    for (final top in tops.toList()..sort()) {
      report.writeln(
        'AREA ${row(top, results.where((item) => (item['area'] as String).startsWith(top)))}',
      );
    }
    report.writeln('TOTAL ${row('all', results)}');
    report.writeln(
      'TIME ${clocks.entries.map((entry) => '${entry.key} ${entry.value.elapsedMilliseconds}ms').join(', ')}',
    );
    report.writeln();
    for (final area in areas.toList()..sort()) {
      report.writeln(
        'SUB  ${row(area, results.where((item) => item['area'] == area))}',
      );
    }
    report.writeln();
    for (final item in results) {
      if (item['area'] case 'badges' || 'icons') {
        report.writeln(
          'CASE ${(item['id'] as String).padRight(40)} '
          'fluffy ${(item['fluffy'] as double).toStringAsFixed(2)}%  '
          'flutter_svg ${(item['flutter_svg'] as double).toStringAsFixed(2)}%  '
          'jovial ${(item['jovial_svg'] as double).toStringAsFixed(2)}%',
        );
      }
    }
    File('$out/report.json').writeAsStringSync(jsonEncode(results));
    File('$out/report.txt').writeAsStringSync(report.toString());
  }, timeout: const Timeout(Duration(minutes: 50)));
}
