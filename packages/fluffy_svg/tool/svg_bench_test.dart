// The Dart side of tool/svg_bench.sh: what drawing SVG costs with
// fluffy_svg (vectors, and its raster cache), flutter_svg and jovial_svg,
// on the same files at the same sizes.
//
//  * costs: per file of each set, parse time, what runs right after the
//    parse returns (fluffy_svg records the picture then, and makes the
//    pictures it shows), the first draw
//    of a freshly parsed picture (recording, then rasterizing), a warm draw (what each
//    frame does once the picture is kept), for the raster cache, the
//    one-time rasterize, and what the main thread spends before the first
//    frame shows the picture (parse, what runs after it, and recording
//    the first draw);
//  * frames: a scrolled grid of 200 icons and a scrolled page of mixed
//    pictures as widgets, each frame's UI work (build, layout, paint
//    recording) and raster work (the frame's layers rasterized);
//  * cpu: the process's CPU time, resident memory (before, after, and the
//    most any frame ended with) and Dart heap over a fixed number of
//    scrolled frames.
//
// Every figure is the median of several warmed runs, the costs taken once
// every renderer has drawn every file ten times. flutter_tester runs
// Dart in JIT (debug) mode and rasterizes on the CPU, so the numbers
// compare the renderers with one another, not with a release build on a
// GPU. Results go to BENCH_OUT/bench.json and the BENCH lines of stdout.
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart' as fsvg;
import 'package:flutter_test/flutter_test.dart';
import 'package:jovial_svg/jovial_svg.dart' as jovial;
import 'package:vm_service/vm_service.dart' as vm;
import 'package:vm_service/vm_service_io.dart' as vm_io;

const double ratio = 2;
const int costRuns = 7;

/// Passes over every file of every set each renderer makes before costs
/// are timed: Dart runs in JIT mode here, and code that only some files
/// reach (a cascade, for the pictures with sheets of their own) is
/// compiled well only after many calls, which dropping each file's first
/// run did not give it.
const int costWarmPasses = 10;
const int warmup = 30;
const int frameCount = 300;
const int cpuFrames = 600;

final Map<String, Object?> results = {};

void report(String line) => stdout.writeln('BENCH $line');

List<File> svgFiles(String dir) => [
  for (final entity in Directory(dir).listSync(recursive: true))
    if (entity is File && entity.path.endsWith('.svg')) entity,
]..sort((a, b) => a.path.compareTo(b.path));

double median(List<double> values) {
  if (values.isEmpty) return double.nan;
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

double percentile(List<double> values, double share) {
  if (values.isEmpty) return double.nan;
  final sorted = [...values]..sort();
  final index = ((sorted.length - 1) * share).round();
  return sorted[index];
}

/// The size a file of [set] is drawn at, in logical pixels.
ui.Size sizeFor(String set, double width, double height) {
  if (set == 'icons') return const ui.Size(24, 24);
  final scale = switch (set) {
    'badges' => 1.0,
    _ => math.min(1, 400 / math.max(width, height)),
  };
  return ui.Size(
    math.max(1, (width * scale).roundToDouble()),
    math.max(1, (height * scale).roundToDouble()),
  );
}

Future<double> rasterMicros(ui.Picture picture, ui.Size size) async {
  final clock = Stopwatch()..start();
  final image = await picture.toImage(
    (size.width * ratio).ceil(),
    (size.height * ratio).ceil(),
  );
  clock.stop();
  image.dispose();
  return clock.elapsedMicroseconds.toDouble();
}

/// Records [draw] on a canvas scaled to device pixels: its microseconds
/// and the picture.
(double, ui.Picture) record(void Function(ui.Canvas canvas) draw) {
  final clock = Stopwatch()..start();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(ratio);
  draw(canvas);
  final picture = recorder.endRecording();
  clock.stop();
  return (clock.elapsedMicroseconds.toDouble(), picture);
}

final class Costs {
  final List<double> parse = [];
  final List<double> afterParse = [];
  final List<double> firstRecord = [];
  final List<double> firstRaster = [];
  final List<double> warmRecord = [];
  final List<double> warmRaster = [];
  final List<double> rasterize = [];

  /// What the main thread spends before the first frame shows the
  /// picture: parse, what runs after it and recording the first draw.
  final List<double> mainThread = [];

  /// [mainThread] for each run of one file.
  List<double> get runTotals => [
    for (var run = 0; run < parse.length && run < firstRecord.length; run++)
      parse[run] +
          switch (run < afterParse.length) {
            true => afterParse[run],
            false => 0,
          } +
          firstRecord[run],
  ];

  Map<String, double> summary() => {
    'parse_us': median(parse),
    if (afterParse.isNotEmpty) 'after_parse_us': median(afterParse),
    'first_record_us': median(firstRecord),
    'first_raster_us': median(firstRaster),
    'warm_record_us': median(warmRecord),
    'warm_raster_us': median(warmRaster),
    if (rasterize.isNotEmpty) 'rasterize_once_us': median(rasterize),
    'main_thread_us': median(mainThread),
  };
}

/// Parses and records every file of [files] [costWarmPasses] times with
/// each renderer, so the code every one runs is compiled before it is
/// timed.
Future<void> warmRenderers(List<File> files) async {
  final texts = [for (final file in files) file.readAsStringSync()];
  for (var pass = 0; pass < costWarmPasses; pass++) {
    for (final text in texts) {
      final image = SvgImage.parse(text);
      if (image == null) continue;
      await Future<void>.microtask(() {});
      if (image.hasImages) await image.loadImages();
      final (_, picture) = record(
        (canvas) => image.paint(
          canvas,
          ui.Rect.fromLTWH(0, 0, image.width, image.height),
        ),
      );
      picture.dispose();
      try {
        fsvg.svg.cache.clear();
        final info = await fsvg.vg.loadPicture(
          fsvg.SvgStringLoader(text),
          null,
        );
        info.picture.dispose();
      } on Object {
        // As in the timed runs.
      }
      try {
        final si = jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
        await si.prepareImages();
        final (_, shot) = record(si.paint);
        shot.dispose();
        si.unprepareImages();
      } on Object {
        // As in the timed runs.
      }
    }
  }
}

/// Per file medians of [costRuns] runs, folded into the medians over the
/// files of a set.
Future<Map<String, Object>> measureCosts(
  String set,
  List<File> files,
) async {
  final perRenderer = {
    for (final name in [
      'fluffy_svg vector',
      'fluffy_svg raster cache',
      'flutter_svg',
      'jovial_svg',
    ])
      name: Costs(),
  };
  // Each file's parse and first draw, by renderer, for a set whose files
  // differ in size so much that the median file says little.
  final perFile = <String, Map<String, Map<String, double>>>{};
  for (final file in files) {
    final text = file.readAsStringSync();
    final natural = SvgImage.parse(text);
    if (natural == null) continue;
    final size = sizeFor(set, natural.width, natural.height);
    final box = ui.Offset.zero & size;
    final fileCosts = {for (final name in perRenderer.keys) name: Costs()};
    for (var run = 0; run < costRuns; run++) {
      // fluffy_svg: parse, first draw of the fresh picture, warm draws of
      // the picture its cache keeps.
      final parseClock = Stopwatch()..start();
      final image = SvgImage.parse(text);
      parseClock.stop();
      if (image == null) continue;
      // What runs after the parse returns and before the first draw: the
      // recording the parse leaves for right after it, and making the
      // pictures the document shows (a picture of bitmaps is recorded once
      // they are made), which the widget asks for only of a document that
      // shows some.
      final afterClock = Stopwatch()..start();
      await Future<void>.microtask(() {});
      if (image.hasImages) await image.loadImages();
      afterClock.stop();
      final vector = fileCosts['fluffy_svg vector'];
      final cached = fileCosts['fluffy_svg raster cache'];
      if (vector == null || cached == null) continue;
      vector.parse.add(parseClock.elapsedMicroseconds.toDouble());
      cached.parse.add(parseClock.elapsedMicroseconds.toDouble());
      vector.afterParse.add(afterClock.elapsedMicroseconds.toDouble());
      cached.afterParse.add(afterClock.elapsedMicroseconds.toDouble());
      final (firstMicros, firstPicture) = record(
        (canvas) => image.paint(canvas, box),
      );
      vector.firstRecord.add(firstMicros);
      vector.firstRaster.add(await rasterMicros(firstPicture, size));
      firstPicture.dispose();
      final pictures = SvgPictureCache();
      pictures.pictureOf(image, size.width, size.height);
      final (warmMicros, warmPicture) = record(
        (canvas) => canvas.drawPicture(
          pictures.pictureOf(image, size.width, size.height),
        ),
      );
      vector.warmRecord.add(warmMicros);
      vector.warmRaster.add(await rasterMicros(warmPicture, size));
      warmPicture.dispose();
      pictures.clear();

      // The raster cache: the one-time rasterize, then a bitmap drawn.
      final rasters = SvgRasterCache();
      final pixelWidth = (size.width * ratio).round();
      final pixelHeight = (size.height * ratio).round();
      final onceClock = Stopwatch()..start();
      final first = rasters.rasterOf(image, pixelWidth, pixelHeight);
      // The bitmap is made on the raster thread, and again ahead of time to
      // replace the first; waiting for that waits for both.
      if (first != null) await rasters.settled;
      onceClock.stop();
      final bitmap = rasters.rasterOf(image, pixelWidth, pixelHeight);
      // A picture too large to keep is drawn as vectors, as the widget
      // draws it.
      cached.firstRecord.add(firstMicros);
      cached.firstRaster.add(vector.firstRaster.last);
      if (bitmap == null) {
        cached.warmRecord.add(vector.warmRecord.last);
        cached.warmRaster.add(vector.warmRaster.last);
      }
      if (bitmap != null) {
        cached.rasterize.add(onceClock.elapsedMicroseconds.toDouble());
        final paint = ui.Paint()..filterQuality = ui.FilterQuality.low;
        final (bitmapMicros, bitmapPicture) = record(
          (canvas) => canvas.drawImageRect(
            bitmap,
            ui.Rect.fromLTWH(0, 0, pixelWidth * 1.0, pixelHeight * 1.0),
            box,
            paint,
          ),
        );
        cached.warmRecord.add(bitmapMicros);
        cached.warmRaster.add(await rasterMicros(bitmapPicture, size));
        bitmapPicture.dispose();
        // The widget draws a picture a filter blurs from its bitmap with
        // rasterize off too, so its blur is not worked out every frame.
        if (image.blurs) {
          vector.warmRecord.last = cached.warmRecord.last;
          vector.warmRaster.last = cached.warmRaster.last;
        }
      }
      rasters.clear();

      // flutter_svg: its loader parses and builds a picture.
      final flutterSvg = fileCosts['flutter_svg'];
      if (flutterSvg != null) {
        try {
          // Its cache would answer a load of the same text at once.
          fsvg.svg.cache.clear();
          final loadClock = Stopwatch()..start();
          final info = await fsvg.vg.loadPicture(
            fsvg.SvgStringLoader(text),
            null,
          );
          loadClock.stop();
          flutterSvg.parse.add(loadClock.elapsedMicroseconds.toDouble());
          void draw(ui.Canvas canvas) {
            if (info.size.width > 0 && info.size.height > 0) {
              canvas.scale(
                size.width / info.size.width,
                size.height / info.size.height,
              );
            }
            canvas.drawPicture(info.picture);
          }

          final (first, firstShot) = record(draw);
          flutterSvg.firstRecord.add(first);
          flutterSvg.firstRaster.add(await rasterMicros(firstShot, size));
          firstShot.dispose();
          final (warm, warmShot) = record(draw);
          flutterSvg.warmRecord.add(warm);
          flutterSvg.warmRaster.add(await rasterMicros(warmShot, size));
          warmShot.dispose();
          info.picture.dispose();
        } on Object {
          // A file it cannot read is left out of its figures.
        }
      }

      // jovial_svg: parses into its own tree and paints it each frame.
      final jovialSvg = fileCosts['jovial_svg'];
      if (jovialSvg != null) {
        try {
          final parseJovial = Stopwatch()..start();
          final si = jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
          parseJovial.stop();
          await si.prepareImages();
          jovialSvg.parse.add(parseJovial.elapsedMicroseconds.toDouble());
          void draw(ui.Canvas canvas) {
            final viewport = si.viewport;
            if (viewport.width > 0 && viewport.height > 0) {
              canvas
                ..scale(
                  size.width / viewport.width,
                  size.height / viewport.height,
                )
                ..translate(-viewport.left, -viewport.top);
            }
            si.paint(canvas);
          }

          final (first, firstShot) = record(draw);
          jovialSvg.firstRecord.add(first);
          jovialSvg.firstRaster.add(await rasterMicros(firstShot, size));
          firstShot.dispose();
          final (warm, warmShot) = record(draw);
          jovialSvg.warmRecord.add(warm);
          jovialSvg.warmRaster.add(await rasterMicros(warmShot, size));
          warmShot.dispose();
          si.unprepareImages();
        } on Object {
          // As for flutter_svg.
        }
      }
    }
    // The first run warms the code up; the rest count.
    final name = file.uri.pathSegments.last;
    perFile[name] = {
      for (final MapEntry(:key, :value) in fileCosts.entries)
        key: {
          for (final (cost, values) in [
            ('parse_us', value.parse),
            ('after_parse_us', value.afterParse),
            ('first_record_us', value.firstRecord),
            ('main_thread_us', value.runTotals),
          ])
            if (values.length > 1) cost: median(values.sublist(1)),
        },
    };
    for (final MapEntry(:key, :value) in fileCosts.entries) {
      final into = perRenderer[key];
      if (into == null) continue;
      void fold(List<double> from, List<double> to) {
        if (from.length > 1) to.add(median(from.sublist(1)));
      }

      fold(value.parse, into.parse);
      fold(value.afterParse, into.afterParse);
      fold(value.firstRecord, into.firstRecord);
      fold(value.firstRaster, into.firstRaster);
      fold(value.warmRecord, into.warmRecord);
      fold(value.warmRaster, into.warmRaster);
      fold(value.rasterize, into.rasterize);
      fold(value.runTotals, into.mainThread);
    }
  }
  return {
    for (final MapEntry(:key, :value) in perRenderer.entries)
      key: value.summary(),
    'per_file': perFile,
  };
}

/// One way of showing a picture as a widget.
typedef PictureWidget = Widget Function(String text, double width);

Map<String, PictureWidget> pictureWidgets(
  Map<String, jovial.ScalableImage> si,
) => {
  'fluffy_svg raster cache': (text, width) =>
      FluffySvg.string(text, width: width, height: width),
  'fluffy_svg vector': (text, width) =>
      FluffySvg.string(text, width: width, height: width, rasterize: false),
  // Given a width and a height, flutter_svg's widget keeps the picture's
  // aspect ratio at that height: a badge asked for at 120 by 120 was 450
  // to 730 wide, drawn larger than with the others and overflowing the
  // rows of the mixed page. In a box of that size it draws its picture in
  // it, as the others do.
  'flutter_svg': (text, width) => SizedBox(
    width: width,
    height: width,
    child: fsvg.SvgPicture.string(text, width: width, height: width),
  ),
  'jovial_svg': (text, width) => SizedBox(
    width: width,
    height: width,
    child: switch (si[text]) {
      final image? => jovial.ScalableImageWidget(si: image),
      null => const SizedBox(),
    },
  ),
};

/// The most resident memory a frame of [scroll] ended with, in bytes.
var sampledRss = 0;

final class FrameTimes {
  final List<double> ui = [];
  final List<double> raster = [];

  Map<String, double> summary() => {
    for (final (name, values) in [('ui', ui), ('raster', raster)]) ...{
      '${name}_median_ms': median(values),
      '${name}_p90_ms': percentile(values, 0.9),
      '${name}_p99_ms': percentile(values, 0.99),
      '${name}_max_ms': values.fold(0.0, math.max),
    },
  };
}

/// Scrolls [child], a scroll view under [controller], one step a frame for
/// [count] frames, timing each frame's UI work (pump) and raster work (its
/// layers rasterized at the device's pixel ratio).
Future<FrameTimes> scroll(
  WidgetTester tester,
  ScrollController controller,
  int count, {
  required bool rasterize,
}) async {
  final times = FrameTimes();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('frame')),
  );
  for (var frame = 0; frame < count; frame++) {
    final extent = controller.position.maxScrollExtent;
    final offset = (frame * 13.7) % math.max(1, extent);
    final clock = Stopwatch()..start();
    controller.jumpTo(offset);
    await tester.pump(const Duration(milliseconds: 16));
    clock.stop();
    times.ui.add(clock.elapsedMicroseconds / 1000);
    if (!rasterize) continue;
    final rasterClock = Stopwatch()..start();
    final image = await tester.runAsync(
      () => boundary.toImage(pixelRatio: ratio),
    );
    rasterClock.stop();
    image?.dispose();
    times.raster.add(rasterClock.elapsedMicroseconds / 1000);
    sampledRss = math.max(sampledRss, ProcessInfo.currentRss);
  }
  return times;
}

Widget iconGrid(
  List<String> icons,
  PictureWidget widget,
  ScrollController controller,
) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(
      key: const ValueKey('frame'),
      child: SizedBox(
        width: 400,
        height: 600,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: GridView.builder(
            controller: controller,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 10,
            ),
            itemCount: 200,
            itemBuilder: (context, index) =>
                Center(child: widget(icons[index % icons.length], 24)),
          ),
        ),
      ),
    ),
  ),
);

Widget mixedPage(
  List<String> icons,
  List<String> badges,
  List<String> illustrations,
  PictureWidget widget,
  ScrollController controller,
) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(
      key: const ValueKey('frame'),
      child: SizedBox(
        width: 600,
        height: 600,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: ListView.builder(
            controller: controller,
            itemCount: 60,
            itemExtent: 140,
            itemBuilder: (context, index) => Row(
              children: [
                widget(icons[index % icons.length], 32),
                const SizedBox(width: 8),
                widget(badges[index % badges.length], 120),
                const SizedBox(width: 8),
                widget(illustrations[index % illustrations.length], 128),
              ],
            ),
          ),
        ),
      ),
    ),
  ),
);

Widget glyphGrid(ScrollController controller) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(
      key: const ValueKey('frame'),
      child: SizedBox(
        width: 400,
        height: 600,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: GridView.builder(
            controller: controller,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 10,
            ),
            itemCount: 200,
            itemBuilder: (context, index) => Center(
              child: Text(
                String.fromCharCode(0xE000 + index % 101),
                style: const TextStyle(
                  fontSize: 24,
                  color: Color(0xFF6A9FB5),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Scrolls the glyph grid without counting it: the first scenes a process
/// draws run slower, whichever they are, which favoured the renderers
/// measured last.
Future<void> warmUp(WidgetTester tester) async {
  final controller = ScrollController();
  await tester.pumpWidget(glyphGrid(controller));
  await scroll(tester, controller, 4 * warmup, rasterize: true);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

/// The CPU time this process has used, user and system, in milliseconds.
double cpuMillis() {
  final stat = File('/proc/self/stat').readAsStringSync();
  final fields = stat.substring(stat.lastIndexOf(')') + 2).split(' ');
  final ticks = int.parse(fields[11]) + int.parse(fields[12]);
  return ticks * 1000 / clockTicks;
}

final int clockTicks =
    int.tryParse(
      (Process.runSync('getconf', ['CLK_TCK']).stdout as String).trim(),
    ) ??
    100;

/// The Dart heap in use, in MB, from the VM service when the run enabled
/// it (`--enable-vmservice`), else `null`.
Future<double?> dartHeapMb() async {
  final info = await developer.Service.getInfo();
  final uri = info.serverWebSocketUri;
  if (uri == null) return null;
  final service = await vm_io.vmServiceConnectUri(uri.toString());
  try {
    final isolateId = developer.Service.getIsolateId(Isolate.current) ?? '';
    final usage = await service.getMemoryUsage(isolateId);
    return (usage.heapUsage ?? 0) / (1024 * 1024);
  } on vm.RPCError {
    return null;
  } finally {
    await service.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['BENCH_OUT'] ?? '.';
  final part = Platform.environment['BENCH_PART'] ?? 'all';
  final icons = [
    for (final file in svgFiles('tool/corpus/lumide_icons'))
      file.readAsStringSync(),
  ];
  final badges = [
    for (final file in svgFiles('tool/corpus/badges')) file.readAsStringSync(),
  ];
  final illustrations = [
    for (final file in svgFiles('tool/corpus/illustrations'))
      file.readAsStringSync(),
  ];

  tearDownAll(() {
    File('$out/bench.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert(results),
      );
  });

  test('costs per file', () async {
    if (part != 'all' && part != 'costs') return;
    final costs = <String, Object?>{};
    await warmRenderers([
      for (final dir in [
        'tool/corpus/lumide_icons',
        'tool/corpus/badges',
        'tool/corpus/illustrations',
      ])
        ...svgFiles(dir),
    ]);
    for (final (set, dir) in [
      ('icons', 'tool/corpus/lumide_icons'),
      ('badges', 'tool/corpus/badges'),
      ('illustrations', 'tool/corpus/illustrations'),
    ]) {
      final measured = await measureCosts(set, svgFiles(dir));
      costs[set] = measured;
      for (final MapEntry(:key, :value) in measured.entries) {
        if (value is! Map<String, double>) continue;
        report(
          'COST $set ${key.padRight(24)} ${[for (final MapEntry(key: name, value: micros) in value.entries) '$name=${micros.toStringAsFixed(0)}'].join(' ')}',
        );
      }
    }
    results['costs'] = costs;
  }, timeout: const Timeout(Duration(minutes: 40)));

  final jovialImages = <String, jovial.ScalableImage>{};

  Future<void> prepareJovial() async {
    for (final text in {...icons, ...badges, ...illustrations}) {
      if (jovialImages.containsKey(text)) continue;
      try {
        final si = jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
        await si.prepareImages();
        jovialImages[text] = si;
      } on Object {
        // Left blank, as jovial_svg cannot read it.
      }
    }
  }

  testWidgets('frames', (tester) async {
    if (part != 'all' && part != 'frames') return;
    await tester.runAsync(prepareJovial);
    // The pictures are drawn for the pixel ratio the frames are rasterized
    // at, as on a device.
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.resetDevicePixelRatio);
    await warmUp(tester);
    final frames = <String, Object?>{};
    final widgets = pictureWidgets(jovialImages);
    for (final scene in ['icons', 'mixed']) {
      final sceneFrames = <String, Object?>{};
      final ways = <String, PictureWidget?>{
        ...widgets,
        if (scene == 'icons') 'IconData glyphs': null,
      };
      for (final MapEntry(:key, :value) in ways.entries) {
        FluffySvg.clearCaches();
        final controller = ScrollController();
        final page = switch ((scene, value)) {
          ('icons', final widget?) => iconGrid(icons, widget, controller),
          ('icons', null) => glyphGrid(controller),
          (_, final widget?) => mixedPage(
            icons,
            badges,
            illustrations,
            widget,
            controller,
          ),
          _ => const SizedBox(),
        };
        await tester.pumpWidget(page);
        // flutter_svg parses in the background; let it and caches settle.
        for (var turn = 0; turn < 10; turn++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await scroll(tester, controller, warmup, rasterize: true);
        final times = await scroll(
          tester,
          controller,
          frameCount,
          rasterize: true,
        );
        sceneFrames[key] = times.summary();
        report(
          'FRAME $scene ${key.padRight(24)} ${[for (final MapEntry(key: name, value: millis) in times.summary().entries) '$name=${millis.toStringAsFixed(3)}'].join(' ')}',
        );
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
      frames[scene] = sceneFrames;
    }
    results['frames'] = frames;
  }, timeout: const Timeout(Duration(minutes: 40)));

  testWidgets('cpu and memory', (tester) async {
    if (part != 'all' && part != 'cpu') return;
    await tester.runAsync(prepareJovial);
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.resetDevicePixelRatio);
    await warmUp(tester);
    final cpu = <String, Object?>{};
    final widgets = pictureWidgets(jovialImages);
    for (final scene in ['icons', 'mixed']) {
      final sceneCpu = <String, Object?>{};
      for (final MapEntry(:key, :value) in widgets.entries) {
        FluffySvg.clearCaches();
        final controller = ScrollController();
        final page = switch (scene) {
          'icons' => iconGrid(icons, value, controller),
          _ => mixedPage(icons, badges, illustrations, value, controller),
        };
        await tester.pumpWidget(page);
        for (var turn = 0; turn < 10; turn++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await scroll(tester, controller, warmup, rasterize: true);
        sampledRss = 0;
        final rssBefore = ProcessInfo.currentRss / (1024 * 1024);
        final cpuBefore = cpuMillis();
        final wall = Stopwatch()..start();
        await scroll(tester, controller, cpuFrames, rasterize: true);
        wall.stop();
        final used = cpuMillis() - cpuBefore;
        final heap = await tester.runAsync(dartHeapMb);
        final row = {
          'frames': cpuFrames.toDouble(),
          'cpu_ms': used,
          'wall_ms': wall.elapsedMilliseconds.toDouble(),
          'cpu_percent': 100 * used / math.max(1, wall.elapsedMilliseconds),
          'rss_before_mb': rssBefore,
          'rss_after_mb': ProcessInfo.currentRss / (1024 * 1024),
          'max_rss_mb': sampledRss / (1024 * 1024),
          'dart_heap_mb': ?heap,
          'raster_cache_kib': SvgRasterCache.shared.bytes / 1024,
        };
        sceneCpu[key] = row;
        report(
          'CPU $scene ${key.padRight(24)} ${[for (final MapEntry(key: name, value: amount) in row.entries) '$name=${amount.toStringAsFixed(1)}'].join(' ')}',
        );
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
      cpu[scene] = sceneCpu;
    }
    results['cpu'] = cpu;
  }, timeout: const Timeout(Duration(minutes: 40)));
}
