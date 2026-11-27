// Release-build timings of fluffy_svg, flutter_svg and jovial_svg: one
// renderer per process (BENCH_RENDERER=fluffy|flutter_svg|jovial), run under
// a headless compositor by ../run.sh. Writes BENCH_OUT/<renderer>_<rep>.json
// and exits by itself.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_svg/engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart' as fsvg;
import 'package:jovial_svg/jovial_svg.dart' as jovial;

const double ratio = 2;
const int costRuns = 7;
const int warmPasses = 2;
const int warmupFrames = 30;
const int sceneFrames = 300;

final env = Platform.environment;
final renderer = env['BENCH_RENDERER'] ?? 'fluffy';
final outDir = env['BENCH_OUT'] ?? '/tmp/aotbench_out';
final rep = env['BENCH_REP'] ?? '0';
final quick = env['BENCH_QUICK'] == '1';
final int runsPerFile = switch (quick) {
  true => 2,
  false => costRuns,
};

void log(String line) => stdout.writeln('BENCH $line');

double median(List<double> values) {
  if (values.isEmpty) return double.nan;
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

double percentile(List<double> values, double share) {
  if (values.isEmpty) return double.nan;
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * share).round()];
}

/// CPU time the calling thread has run, in microseconds
/// (`clock_gettime(CLOCK_THREAD_CPUTIME_ID)`): what the main thread
/// spends, without the time it waits for another isolate or the raster
/// thread.
final double Function() threadMicros = () {
  try {
    final libc = ffi.DynamicLibrary.process();
    final malloc = libc
        .lookupFunction<
          ffi.Pointer<ffi.Int64> Function(ffi.IntPtr),
          ffi.Pointer<ffi.Int64> Function(int)
        >('malloc');
    final clockGettime = libc
        .lookupFunction<
          ffi.Int32 Function(ffi.Int32, ffi.Pointer<ffi.Int64>),
          int Function(int, ffi.Pointer<ffi.Int64>)
        >('clock_gettime');
    final spec = malloc(16);
    return () {
      clockGettime(3, spec);
      return spec[0] * 1e6 + spec[1] / 1000;
    };
  } on Object {
    return () => double.nan;
  }
}();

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

(double, ui.Picture) record(void Function(ui.Canvas canvas) draw) {
  final clock = Stopwatch()..start();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(ratio);
  draw(canvas);
  final picture = recorder.endRecording();
  clock.stop();
  return (clock.elapsedMicroseconds.toDouble(), picture);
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

/// One load of one file: every figure in microseconds.
final class Run {
  double parse = 0;
  double after = 0;
  double record = 0;
  double raster = 0;
  double rasterOnce = double.nan;

  /// Wall time from the text to a recorded picture.
  double wall = 0;

  /// The main thread's own CPU time over the same stretch.
  double main = 0;
}

final jovialImages = <String, jovial.ScalableImage>{};

/// The root's own `width` and `height`, or its `viewBox`'s, read from the
/// text without any renderer, so no renderer is warmed before it is timed.
(double, double) naturalSize(String text) {
  final tag = RegExp(r'<svg\b[^>]*>').firstMatch(text)?.group(0) ?? '';
  double? number(String name) {
    final match = RegExp(
      '\\s$name\\s*=\\s*["\']\\s*([0-9.]+)\\s*(%?)',
    ).firstMatch(tag);
    if (match == null || match.group(2) == '%') return null;
    return double.tryParse(match.group(1) ?? '');
  }

  final box = RegExp(
    r'''viewBox\s*=\s*["']([^"']*)["']''',
  ).firstMatch(tag);
  final parts = [
    for (final part in (box?.group(1) ?? '').trim().split(RegExp(r'[\s,]+')))
      ?double.tryParse(part),
  ];
  final (boxWidth, boxHeight) = switch (parts) {
    [_, _, final w, final h] when w > 0 && h > 0 => (w, h),
    _ => (0.0, 0.0),
  };
  final width = number('width');
  final height = number('height');
  return switch ((width, height)) {
    (final w?, final h?) => (w, h),
    (final w?, null) when boxWidth > 0 => (w, w * boxHeight / boxWidth),
    (null, final h?) when boxHeight > 0 => (h * boxWidth / boxHeight, h),
    (null, null) when boxWidth > 0 => (boxWidth, boxHeight),
    _ => (width ?? 300, height ?? 150),
  };
}

// fluffy-parse-begin
/// fluffy_svg's picture as an app gets it: text past the widget's threshold
/// is parsed on another isolate.
Future<SvgImage?> fluffyParse(String text, {bool? background}) {
  const threshold = SvgSettings.defaultBackgroundParseThreshold;
  final inBackground = background ?? text.length >= threshold;
  return switch (inBackground) {
    true => SvgImage.parseInBackground(text),
    false => Future.value(SvgImage.parse(text)),
  };
}
// fluffy-parse-end

Future<Run?> runOnce(String text, String set, {bool? background}) async {
  final (naturalWidth, naturalHeight) = naturalSize(text);
  final size = sizeFor(set, naturalWidth, naturalHeight);
  final box = ui.Offset.zero & size;
  final run = Run();
  final threadStart = threadMicros();
  final wall = Stopwatch()..start();
  ui.Picture picture;
  switch (renderer) {
    case 'fluffy':
      final parseClock = Stopwatch()..start();
      final image = await fluffyParse(text, background: background);
      parseClock.stop();
      if (image == null) return null;
      run.parse = parseClock.elapsedMicroseconds.toDouble();
      final afterClock = Stopwatch()..start();
      await Future<void>.microtask(() {});
      if (image.hasImages) await image.loadImages();
      afterClock.stop();
      run.after = afterClock.elapsedMicroseconds.toDouble();
      final (micros, shot) = record((canvas) => image.paint(canvas, box));
      run.record = micros;
      picture = shot;
      wall.stop();
      run.main = threadMicros() - threadStart;
      run.wall = wall.elapsedMicroseconds.toDouble();
      run.raster = await rasterMicros(picture, size);
      picture.dispose();
      final rasters = SvgRasterCache();
      final w = (size.width * ratio).round();
      final h = (size.height * ratio).round();
      final once = Stopwatch()..start();
      if (rasters.rasterOf(image, w, h) != null) await rasters.settled;
      once.stop();
      if (rasters.rasterOf(image, w, h) != null) {
        run.rasterOnce = once.elapsedMicroseconds.toDouble();
      }
      rasters.clear();
    case 'flutter_svg':
      fsvg.svg.cache.clear();
      final parseClock = Stopwatch()..start();
      final info = await fsvg.vg.loadPicture(fsvg.SvgStringLoader(text), null);
      parseClock.stop();
      run.parse = parseClock.elapsedMicroseconds.toDouble();
      final (micros, shot) = record((canvas) {
        if (info.size.width > 0 && info.size.height > 0) {
          canvas.scale(
            size.width / info.size.width,
            size.height / info.size.height,
          );
        }
        canvas.drawPicture(info.picture);
      });
      run.record = micros;
      wall.stop();
      run.main = threadMicros() - threadStart;
      run.wall = wall.elapsedMicroseconds.toDouble();
      run.raster = await rasterMicros(shot, size);
      shot.dispose();
      info.picture.dispose();
    default:
      final parseClock = Stopwatch()..start();
      final si = jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
      parseClock.stop();
      run.parse = parseClock.elapsedMicroseconds.toDouble();
      await si.prepareImages();
      final (micros, shot) = record((canvas) {
        final viewport = si.viewport;
        if (viewport.width > 0 && viewport.height > 0) {
          canvas
            ..scale(size.width / viewport.width, size.height / viewport.height)
            ..translate(-viewport.left, -viewport.top);
        }
        si.paint(canvas);
      });
      run.record = micros;
      wall.stop();
      run.main = threadMicros() - threadStart;
      run.wall = wall.elapsedMicroseconds.toDouble();
      run.raster = await rasterMicros(shot, size);
      shot.dispose();
      si.unprepareImages();
  }
  return run;
}

Future<Run?> tryRun(String text, String set, {bool? background}) async {
  try {
    return await runOnce(text, set, background: background);
  } on Object {
    return null;
  }
}

Map<String, double> summarize(List<Run> runs) => {
  'parse_us': median([for (final r in runs) r.parse]),
  'after_parse_us': median([for (final r in runs) r.after]),
  'record_us': median([for (final r in runs) r.record]),
  'raster_toimage_us': median([for (final r in runs) r.raster]),
  'main_thread_cpu_us': median([for (final r in runs) r.main]),
  'wall_us': median([for (final r in runs) r.wall]),
  'rasterize_once_us': median([
    for (final r in runs)
      if (!r.rasterOnce.isNaN) r.rasterOnce,
  ]),
};

/// Per-file medians of [runs] runs folded into a median over the files.
Map<String, Object> fold(List<List<Run>> perFile) => {
  ...summarize([
    for (final runs in perFile)
      if (runs.isNotEmpty)
        Run()
          ..parse = median([for (final r in runs) r.parse])
          ..after = median([for (final r in runs) r.after])
          ..record = median([for (final r in runs) r.record])
          ..raster = median([for (final r in runs) r.raster])
          ..rasterOnce = median([
            for (final r in runs)
              if (!r.rasterOnce.isNaN) r.rasterOnce,
          ])
          ..main = median([for (final r in runs) r.main])
          ..wall = median([for (final r in runs) r.wall]),
  ]),
  'files': perFile.where((runs) => runs.isNotEmpty).length,
};

final class Corpus {
  Corpus(this.sets);
  final Map<String, List<(String, String)>> sets;
}

Future<Corpus> loadCorpus() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final assets = manifest.listAssets().toList()..sort();
  final sets = <String, List<(String, String)>>{};
  for (final set in ['icons', 'badges', 'illustrations']) {
    sets[set] = [
      for (final path in assets)
        if (path.startsWith('assets/$set/'))
          (path.split('/').last, await rootBundle.loadString(path)),
    ];
  }
  return Corpus(sets);
}

Future<Map<String, Object?>> measureCosts(Corpus corpus) async {
  final out = <String, Object?>{};
  final cold = <String, Object?>{};
  final coldFirst = <String, Object?>{};
  // Cold: the first load of each file in this process, files in name order,
  // sets in the order icons, badges, illustrations.
  final coldRuns = <String, List<List<Run>>>{};
  final coldPerFile = <String, Object?>{};
  var first = true;
  for (final MapEntry(:key, :value) in corpus.sets.entries) {
    final perFile = <List<Run>>[];
    final names = <String, double>{};
    for (final (name, text) in value) {
      final run = await tryRun(text, key);
      perFile.add([?run]);
      if (run != null) names[name] = run.main;
      if (first && run != null) {
        first = false;
        coldFirst['file'] = '$key/$name';
        coldFirst.addAll(summarize([run]));
      }
    }
    coldRuns[key] = perFile;
    cold[key] = fold(perFile);
    coldPerFile[key] = names;
  }
  out['cold'] = cold;
  out['cold_per_file_main_us'] = coldPerFile;
  out['cold_first_file'] = coldFirst;
  // Warm: after passes over every file, [costRuns] loads of each, the first
  // dropped.
  for (var pass = 0; pass < warmPasses; pass++) {
    for (final MapEntry(:key, :value) in corpus.sets.entries) {
      for (final (_, text) in value) {
        await tryRun(text, key);
      }
    }
  }
  final warm = <String, Object?>{};
  final perFileMain = <String, Object?>{};
  final perFileWall = <String, Object?>{};
  // Two passes, the files in name order and then in the reverse order, and
  // of each file the pass with the lower median: while the collector marks
  // the old generation, tens of milliseconds after a scavenge promoted
  // enough, everything the main thread runs takes about 30% longer, and
  // which files that falls on changed from process to process.
  final passes = <String, List<List<Run>>>{
    for (final MapEntry(:key, :value) in corpus.sets.entries)
      for (final (name, _) in value) '$key/$name': [],
  };
  for (final reversed in [false, true]) {
    final sets = corpus.sets.entries.toList();
    for (final MapEntry(:key, :value) in switch (reversed) {
      true => sets.reversed,
      false => sets,
    }) {
      for (final (name, text) in switch (reversed) {
        true => value.reversed,
        false => value,
      }) {
        final runs = <Run>[];
        for (var i = 0; i < runsPerFile; i++) {
          final run = await tryRun(text, key);
          if (run != null && i > 0) runs.add(run);
        }
        passes['$key/$name']?.add(runs);
      }
    }
  }
  for (final MapEntry(:key, :value) in corpus.sets.entries) {
    final perFile = <List<Run>>[];
    final names = <String, double>{};
    final walls = <String, double>{};
    for (final (name, _) in value) {
      final candidates = [
        for (final runs in passes['$key/$name'] ?? <List<Run>>[])
          if (runs.isNotEmpty) runs,
      ];
      if (candidates.isEmpty) {
        perFile.add([]);
        continue;
      }
      final runs = candidates.reduce(
        (a, b) => switch (median([for (final r in a) r.main]) <=
            median([for (final r in b) r.main])) {
          true => a,
          false => b,
        },
      );
      perFile.add(runs);
      names[name] = median([for (final r in runs) r.main]);
      walls[name] = median([for (final r in runs) r.wall]);
    }
    warm[key] = fold(perFile);
    perFileMain[key] = names;
    perFileWall[key] = walls;
    log('COST $key $renderer ${warm[key]}');
  }
  out['warm'] = warm;
  out['warm_per_file_main_us'] = perFileMain;
  out['warm_per_file_wall_us'] = perFileWall;
  return out;
}

/// fluffy_svg alone: each file parsed in place and on another isolate,
/// alternately, warm, to find the size past which the isolate costs the
/// main thread less.
Future<Map<String, Object?>> measureCrossover(Corpus corpus) async {
  for (final background in [false, true]) {
    for (final MapEntry(:key, :value) in corpus.sets.entries) {
      for (final (_, text) in value) {
        await tryRun(text, key, background: background);
      }
    }
  }
  final out = <String, Object?>{};
  // What an isolate costs before any parse: one that does nothing, and one
  // that parses a small icon, styled from nothing as a new isolate is.
  final icon = corpus.sets['icons']?.first.$2 ?? '<svg/>';
  Future<double> wallOf(Future<Object?> Function() work) async {
    final clock = Stopwatch()..start();
    await work();
    return clock.elapsedMicroseconds.toDouble();
  }

  final noop = <double>[];
  final iconInIsolate = <double>[];
  for (var i = 0; i < runsPerFile; i++) {
    noop.add(await wallOf(() => Isolate.run(() => 0)));
    iconInIsolate.add(
      await wallOf(() => Isolate.run(() => SvgImage.parse(icon)?.width)),
    );
  }
  out['isolate_noop_wall_us'] = median(noop);
  out['isolate_icon_parse_wall_us'] = median(iconInIsolate);
  for (final MapEntry(:key, :value) in corpus.sets.entries) {
    for (final (name, text) in value) {
      final inPlace = <Run>[];
      final isolate = <Run>[];
      for (var i = 0; i < runsPerFile; i++) {
        final a = await tryRun(text, key, background: false);
        final b = await tryRun(text, key, background: true);
        if (i == 0) continue;
        if (a != null) inPlace.add(a);
        if (b != null) isolate.add(b);
      }
      out['$key/$name'] = {
        'chars': text.length,
        'in_place_main_us': median([for (final r in inPlace) r.main]),
        'in_place_wall_us': median([for (final r in inPlace) r.wall]),
        'isolate_main_us': median([for (final r in isolate) r.main]),
        'isolate_wall_us': median([for (final r in isolate) r.wall]),
      };
    }
  }
  log('CROSSOVER $out');
  return out;
}

// Frames -------------------------------------------------------------------

final root = ValueNotifier<Widget>(const SizedBox());
final timings = <ui.FrameTiming>[];

typedef PictureWidget = Widget Function(String text, double width);

Map<String, PictureWidget> variants() => switch (renderer) {
  'fluffy' => {
    'raster cache': (text, width) =>
        FluffySvg.string(text, width: width, height: width),
    'vector': (text, width) =>
        FluffySvg.string(text, width: width, height: width, rasterize: false),
  },
  'flutter_svg' => {
    'default': (text, width) => SizedBox(
      width: width,
      height: width,
      child: fsvg.SvgPicture.string(text, width: width, height: width),
    ),
  },
  _ => {
    'default': (text, width) => SizedBox(
      width: width,
      height: width,
      child: switch (jovialImages[text]) {
        final image? => jovial.ScalableImageWidget(si: image),
        null => const SizedBox(),
      },
    ),
  },
};

Widget frame(double width, double height, Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      height: height,
      child: ColoredBox(color: const Color(0xFFFFFFFF), child: child),
    ),
  ),
);

Widget iconGrid(List<String> icons, PictureWidget w, ScrollController c) =>
    frame(
      400,
      600,
      GridView.builder(
        controller: c,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 10,
        ),
        itemCount: 200,
        itemBuilder: (context, index) =>
            Center(child: w(icons[index % icons.length], 24)),
      ),
    );

Widget mixedPage(
  List<String> icons,
  List<String> badges,
  List<String> illustrations,
  PictureWidget w,
  ScrollController c,
) => frame(
  600,
  600,
  ListView.builder(
    controller: c,
    itemCount: 60,
    itemExtent: 140,
    itemBuilder: (context, index) => Row(
      children: [
        w(icons[index % icons.length], 32),
        const SizedBox(width: 8),
        w(badges[index % badges.length], 120),
        const SizedBox(width: 8),
        w(illustrations[index % illustrations.length], 128),
      ],
    ),
  ),
);

Future<void> sleep(int millis) =>
    Future<void>.delayed(Duration(milliseconds: millis));

/// Scrolls [controller] one step a frame for [total] frames, each step
/// made after the frame before it was drawn.
Future<void> scrollFrames(ScrollController controller, int total) {
  final done = Completer<void>();
  var frame = 0;
  void step(Duration _) {
    if (frame >= total) {
      done.complete();
      return;
    }
    final extent = controller.position.maxScrollExtent;
    controller.jumpTo((frame * 13.7) % math.max(1, extent));
    frame++;
    SchedulerBinding.instance
      ..addPostFrameCallback(step)
      ..scheduleFrame();
  }

  SchedulerBinding.instance
    ..addPostFrameCallback(step)
    ..scheduleFrame();
  return done.future;
}

Future<Map<String, double>> runScene(
  Widget Function(ScrollController) build,
) async {
  FluffySvg.clearCaches();
  final controller = ScrollController();
  root.value = build(controller);
  // Pictures load (flutter_svg parses in another isolate), caches settle.
  await sleep(1500);
  await scrollFrames(controller, warmupFrames);
  await sleep(1500);
  timings.clear();
  final total = switch (quick) {
    true => 60,
    false => sceneFrames,
  };
  await scrollFrames(controller, total);
  await sleep(2000);
  final mine = switch (timings.length > total) {
    true => timings.sublist(timings.length - total),
    false => [...timings],
  };
  root.value = const SizedBox();
  await sleep(300);
  controller.dispose();
  final ui = [for (final t in mine) t.buildDuration.inMicroseconds / 1000];
  final raster = [for (final t in mine) t.rasterDuration.inMicroseconds / 1000];
  final spans = [for (final t in mine) t.totalSpan.inMicroseconds / 1000];
  final slowest = [for (var i = 0; i < ui.length; i++) i]
    ..sort((a, b) => ui[b].compareTo(ui[a]));
  return {
    'frames': mine.length.toDouble(),
    // The five frames with the longest UI time, by index: which frames of
    // the scroll the long ones are.
    for (final i in slowest.take(5)) 'ui_slow_frame_$i': ui[i],
    for (final (name, values) in [
      ('ui', ui),
      ('raster', raster),
      ('total', spans),
    ]) ...{
      '${name}_median_ms': median(values),
      '${name}_p90_ms': percentile(values, 0.9),
      '${name}_p99_ms': percentile(values, 0.99),
      '${name}_max_ms': values.fold(0.0, math.max),
    },
  };
}

Future<Map<String, Object?>> measureFrames(Corpus corpus) async {
  List<String> texts(String set) => [
    for (final (_, text) in corpus.sets[set] ?? const <(String, String)>[])
      text,
  ];
  final icons = texts('icons');
  final badges = texts('badges');
  final illustrations = texts('illustrations');
  for (final text in {...icons, ...badges, ...illustrations}) {
    try {
      final si = jovial.ScalableImage.fromSvgString(text, warnF: (_) {});
      await si.prepareImages();
      jovialImages[text] = si;
    } on Object {
      // Left blank: jovial_svg cannot read it.
    }
  }
  final out = <String, Object?>{};
  var ways = variants().entries.toList();
  if (int.tryParse(rep) case final n? when n.isOdd) {
    ways = ways.reversed.toList();
  }
  // A scene drawn and dropped first: the first scenes a process draws run
  // slower, whichever they are.
  final spare = variants().values.first;
  await runScene((c) => iconGrid(icons, spare, c));
  for (final scene in ['icons', 'mixed']) {
    final sceneOut = <String, Object?>{};
    for (final MapEntry(:key, :value) in ways) {
      final stats = await runScene(
        (c) => switch (scene) {
          'icons' => iconGrid(icons, value, c),
          _ => mixedPage(icons, badges, illustrations, value, c),
        },
      );
      sceneOut[key] = stats;
      log('FRAME $scene $renderer $key $stats');
    }
    out[scene] = sceneOut;
  }
  return out;
}

Object? clean(Object? value) => switch (value) {
  final double number when number.isNaN || number.isInfinite => null,
  final Map<Object?, Object?> map => {
    for (final MapEntry(:key, value: inner) in map.entries)
      '$key': clean(inner),
  },
  final List<Object?> list => [for (final inner in list) clean(inner)],
  _ => value,
};

Future<void> main() async {
  unawaited(
    runZonedGuarded(run, (error, stack) {
      stderr.writeln('BENCH FAILED $error\n$stack');
      exit(1);
    }),
  );
}

Future<void> run() async {
  WidgetsFlutterBinding.ensureInitialized();
  // BENCH_WARMUP=1 readies fluffy_svg as an app can at startup, before
  // runApp (FluffySvg.warmUp): its own cost is reported, and the first file
  // of the cold loads comes after it.
  final warmUp = <String, Object?>{};
  if (env['BENCH_WARMUP'] == '1' && renderer == 'fluffy') {
    final before = threadMicros();
    FluffySvg.warmUp();
    warmUp['main_us'] = threadMicros() - before;
  }
  runApp(
    ValueListenableBuilder<Widget>(
      valueListenable: root,
      builder: (context, widget, _) => widget,
    ),
  );
  SchedulerBinding.instance.addTimingsCallback(timings.addAll);
  await sleep(1000);
  final view = ui.PlatformDispatcher.instance.views.first;
  final meta = {
    'renderer': renderer,
    'rep': rep,
    'mode': switch ((kReleaseMode, kProfileMode)) {
      (true, _) => 'release',
      (_, true) => 'profile',
      _ => 'debug',
    },
    'dpr': view.devicePixelRatio,
    'physical_size': '${view.physicalSize.width}x${view.physicalSize.height}',
    'thread_clock': !threadMicros().isNaN,
    'warm_up': warmUp,
    'dart': Platform.version,
    'env': {
      for (final key in [
        'GDK_SCALE',
        'LIBGL_ALWAYS_SOFTWARE',
        'GDK_BACKEND',
        'WLR_RENDERER',
        'BENCH_BACKEND',
      ])
        key: env[key],
    },
  };
  log('META $meta');
  final corpus = await loadCorpus();
  final result = <String, Object?>{'meta': meta};
  // BENCH_ONLY=costs, frames or crossover (fluffy_svg alone) runs one part.
  final only = env['BENCH_ONLY'] ?? '';
  if (only.isEmpty || only == 'costs') {
    result['costs'] = await measureCosts(corpus);
  }
  if (only == 'crossover') {
    result['crossover'] = await measureCrossover(corpus);
  }
  if (only.isEmpty || only == 'frames') {
    result['frames'] = await measureFrames(corpus);
  }
  result['rss_mb'] = ProcessInfo.maxRss / (1024 * 1024);
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/${renderer}_$rep.json',
  ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(clean(result)));
  log('DONE');
  exit(0);
}
