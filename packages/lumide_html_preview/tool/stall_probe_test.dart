// How long loading a saved page holds the main isolate, as a browser tab
// with the default loader loads a web page: the page and its files come from
// the site's folder through a fetcher that answers as a server would, the
// session styles and runs script in 8 ms slices, and a frame is laid out and
// painted every 16.7 ms when the page asks for one, with idle layout between
// frames, as the view does. Run through tool/stall_probe.sh, which runs each
// page in its own capped process under the bench lock:
//   STALL_SITE    the site's folder, holding index.html
//   STALL_RUNS    measured loads (default 3)
//   STALL_WARMUP  loads before them, so the compiler settles (default 2)
//   STALL_WALL_MS the longest a load may take to settle (default 30000)
//   STALL_DETAIL  1 to list what ran in the longest block: the calls it ran
//                 under, where script forced engine work, the leaf functions
//   STALL_FOCUS   with STALL_DETAIL, a stage whose longest block is listed
//                 instead (layout, style, script-compile, ...)
// Each load starts with the process caches empty (pictures, sheets, compiled
// scripts), as a first visit does. A 1 ms timer finds the stretches the
// isolate was held (the gaps between its ticks); the CPU samples taken in the
// longest one name the stage it fell in. One STALL line per page: the
// longest block of the median load and its stages, the first paint, the load
// settled, the blocks of 50 ms or more, the frames and the first load's
// longest block (cold, the compiler not yet warm).
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;
import 'package:vm_service/vm_service.dart' as vms;
import 'package:vm_service/vm_service_io.dart';

import 'all_extensions.dart';
import 'shot_fonts.dart';

const double _width = 1280;
const double _height = 800;
const Duration _slice = Duration(milliseconds: 8);
const Duration _frameInterval = Duration(microseconds: 16667);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final site = env['STALL_SITE'];
  test('main-isolate blocks while a page loads', () async {
    if (site == null) {
      markTestSkipped('STALL_SITE is not set');
      return;
    }
    final runs = int.parse(env['STALL_RUNS'] ?? '3');
    final warmups = int.parse(env['STALL_WARMUP'] ?? '2');
    final wallMs = int.parse(env['STALL_WALL_MS'] ?? '30000');
    final name = p.basename(p.normalize(site));
    final bytes = File(p.join(site, 'index.html')).readAsBytesSync();
    final profile = await _Samples.connect();
    final loads = <_Load>[];
    for (var run = 0; run < warmups + runs; run++) {
      _releaseProcessCaches();
      await profile?.clear();
      final load = await _load(name, site, bytes, wallMs);
      // The longest blocks, which name the longest of each stage too.
      await profile?.name([
        for (final block in load.held)
          if (block.micros >= 16000 || identical(block, load.longest)) block,
      ]);
      loads.add(load);
      if (!load.settled) break;
    }
    await profile?.close();
    final cold = loads.first;
    final measured = switch (loads.length > warmups) {
      true => loads.sublist(warmups),
      false => loads,
    };
    final sorted = [...measured]
      ..sort((a, b) => a.longest.micros.compareTo(b.longest.micros));
    final median = sorted[sorted.length ~/ 2];
    stdout.writeln(
      'STALL $name longest=${_ms(median.longest.micros)} '
      'stage=${median.longest.stage} '
      'stages=${median.longest.stages} '
      'firstPaint=${_ms(median.firstPaintMicros)} '
      'settled=${_ms(median.settledMicros)} '
      'over50=${median.over50} frames=${median.frames} '
      'worstFrame=${_ms(median.worstFrameMicros)} '
      'byStage=${median.byStage} '
      'best=${_ms(sorted.first.longest.micros)} '
      'cold=${_ms(cold.longest.micros)} coldStage=${cold.longest.stage} '
      'status=${switch (median.settled) {
        true => 'settled',
        false => 'unsettled',
      }}',
    );
    if (env['STALL_DETAIL'] == '1') {
      // STALL_FOCUS names a stage: the longest block that stage held is
      // shown instead.
      final focus = env['STALL_FOCUS'];
      final shown = median.held.fold(median.longest, (best, block) {
        final better =
            block.stage == focus &&
            (best.stage != focus || block.micros > best.micros);
        return switch (better) {
          true => block,
          false => best,
        };
      });
      stdout.writeln('  block ${_ms(shown.micros)} ${shown.stages}');
      for (final line in shown.detail(12)) {
        stdout.writeln('  $line');
      }
    }
  });
}

String _ms(int micros) => (micros / 1000).toStringAsFixed(1);

/// Lets go of what one load leaves for the next in this process, as a
/// first visit finds it: decoded pictures, parsed sheets, SVG pictures and
/// compiled scripts.
void _releaseProcessCaches() {
  SharedImages.instance.clear();
  SheetCache.shared.clear();
  SvgCache.shared.clear();
  SvgPictureCache.shared.clear();
  SvgRasterCache.shared.clear();
  MemoryCodeCache.shared.clear();
}

/// One load of the page, from the request to the end of the frames after it
/// settled.
final class _Load {
  _Load({
    required this.held,
    required this.longest,
    required this.firstPaintMicros,
    required this.settledMicros,
    required this.settled,
    required this.over50,
    required this.frames,
    required this.worstFrameMicros,
  });

  final List<_Block> held;
  final _Block longest;
  final int firstPaintMicros;
  final int settledMicros;
  final bool settled;
  final int over50;
  final int frames;
  final int worstFrameMicros;

  /// The longest block of each stage that most of a block's samples fell
  /// in, the longest first: how long parsing, compiling or styling held the
  /// isolate at most, even when another stage held it longer.
  String get byStage {
    final longest = <String, int>{};
    for (final block in held) {
      if (block.samples.isEmpty) continue;
      final stage = block.stage;
      if (block.micros <= (longest[stage] ?? 0)) continue;
      longest[stage] = block.micros;
    }
    final ordered = longest.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final MapEntry(key: stage, value: micros) in ordered)
        '$stage:${_ms(micros)}',
    ].join(',');
  }
}

Future<_Load> _load(
  String name,
  String folder,
  Uint8List bytes,
  int wallMs,
) async {
  final origin = 'https://$name.stall.test/';
  final session = PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: '${origin}index.html',
    remote: _SiteFiles(origin, folder),
    extensions: allScriptExtensions,
    fonts: shotFontResolver(),
    styleSlice: _slice,
    scriptSlice: _slice,
  );
  session.document.pump(_width, _height);
  final clock = Stopwatch()..start();
  var firstPaint = -1;
  var settledAt = -1;
  session.onLoadMilestone = (milestone) {
    switch (milestone) {
      case LoadMilestone.firstPaint when firstPaint < 0:
        firstPaint = clock.elapsedMicroseconds;
      case LoadMilestone.settled when settledAt < 0:
        settledAt = clock.elapsedMicroseconds;
      case _:
        break;
    }
  };
  final blocks = _Blocks()..start();
  final frames = _Frames(session)..start();
  session.reloadStream(
    Stream.fromIterable([
      for (var at = 0; at < bytes.length; at += 65536)
        bytes.sublist(at, math.min(bytes.length, at + 65536)),
    ]),
    decoder: Utf8ChunkDecoder.new,
    decodeWhole: (data) => utf8.decode(data, allowMalformed: true),
  );
  while (settledAt < 0 && clock.elapsedMilliseconds < wallMs) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  // The frames and idle layout after the load settled.
  await Future<void>.delayed(const Duration(milliseconds: 500));
  final held = blocks.stop();
  frames.stop();
  session.dispose();
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return _Load(
    held: held,
    longest: held.reduce(
      (a, b) => switch (b.micros > a.micros) {
        true => b,
        false => a,
      },
    ),
    firstPaintMicros: firstPaint,
    settledMicros: settledAt,
    settled: settledAt >= 0,
    over50: held.where((block) => block.micros >= 50000).length,
    frames: frames.count,
    worstFrameMicros: frames.worstMicros,
  );
}

/// The site's files, answered as a server answers them: by the path of the
/// address below [origin], with the type their name gives; another host is
/// out of reach.
final class _SiteFiles implements RemoteFetcher {
  _SiteFiles(this.origin, this.folder);

  final String origin;
  final String folder;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.removeFragment().toString();
    if (!address.startsWith(origin)) return null;
    final path = Uri.decodeComponent(url.path).replaceFirst('/', '');
    final file = File(p.normalize(p.join(folder, path)));
    final inside = p.isWithin(folder, file.path);
    if (!inside || !file.existsSync()) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    final bytes = await file.readAsBytes();
    return RemoteResponse(
      status: 200,
      bytes: bytes,
      url: address,
      headers: {'content-type': _typeOf(path, bytes)},
    );
  }

  static String _typeOf(String path, Uint8List bytes) =>
      switch (p.extension(path).toLowerCase()) {
        '.html' || '.htm' => 'text/html',
        '.css' => 'text/css',
        '.js' || '.mjs' => 'text/javascript',
        '.json' => 'application/json',
        '.svg' => 'image/svg+xml',
        '.png' => 'image/png',
        '.jpg' || '.jpeg' => 'image/jpeg',
        '.gif' => 'image/gif',
        '.webp' => 'image/webp',
        '.avif' => 'image/avif',
        '.ico' => 'image/x-icon',
        '.woff2' => 'font/woff2',
        '.woff' => 'font/woff',
        '.ttf' => 'font/ttf',
        '.otf' => 'font/otf',
        _ => _sniffed(bytes),
      };

  static String _sniffed(Uint8List bytes) {
    final head = ascii.decode(
      bytes.sublist(0, math.min(bytes.length, 64)),
      allowInvalid: true,
    );
    final trimmed = head.trimLeft();
    if (trimmed.startsWith('<svg') || trimmed.startsWith('<?xml')) {
      return 'image/svg+xml';
    }
    if (head.startsWith('\x89PNG')) return 'image/png';
    if (bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return 'image/jpeg';
    }
    if (head.startsWith('GIF8')) return 'image/gif';
    return 'application/octet-stream';
  }
}

/// A frame every 16.7 ms when the page asks for one, as the view draws it:
/// laid out to the view and a little past it, the view painted, then idle
/// layout until the next.
final class _Frames {
  _Frames(this.session);

  final PreviewSession session;
  final IdleLayout _idle = IdleLayout(onLaidOut: (_) {});
  Timer? _vsync;
  FluffyDocument? _shown;
  HtmlPainter? _painter;
  var _wanted = true;
  var count = 0;
  var worstMicros = 0;

  void start() {
    _vsync = Timer.periodic(_frameInterval, (_) => _frame());
  }

  void stop() {
    _vsync?.cancel();
    _idle.cancel();
    _watch(null);
  }

  void _want() => _wanted = true;

  void _watch(FluffyDocument? document) {
    final previous = _shown;
    if (previous != null && !previous.isDisposed) {
      previous
        ..removeListener(_want)
        ..repaints.removeListener(_want);
    }
    _shown = document;
    _painter = null;
    if (document == null) return;
    document
      ..addListener(_want)
      ..repaints.addListener(_want);
    _painter = HtmlPainter(document);
    _wanted = true;
  }

  void _frame() {
    final document = session.document;
    if (!identical(document, _shown)) _watch(document);
    final painter = _painter;
    if (!_wanted || painter == null || document.isDisposed) return;
    _wanted = false;
    final clock = Stopwatch()..start();
    final controller = session.controller;
    final top = controller.scrollY;
    final height = document.pump(
      _width,
      _height,
      visibleBottom: top + _height,
      sliced: document.restyleInSlices,
    );
    if (document.restyleLeft) _wanted = true;
    controller.updateExtent(height, _height);
    final recorder = ui.PictureRecorder();
    painter.paint(
      ui.Canvas(recorder),
      ui.Rect.fromLTWH(0, top, _width, _height),
    );
    recorder.endRecording().dispose();
    document.markPainted();
    _idle.framePainted(document);
    count++;
    worstMicros = math.max(worstMicros, clock.elapsedMicroseconds);
  }
}

/// One stretch the isolate was held, on the timeline clock (microseconds),
/// and the stages its CPU samples fell in.
final class _Block {
  _Block(this.start, this.end);

  final int start;
  final int end;
  final Map<String, int> samples = {};

  /// The running function of each sample with the engine functions that
  /// called it, by sample count.
  final Map<String, int> functions = {};

  /// The outermost engine calls of each sample, by sample count.
  final Map<String, int> entries = {};

  /// Where script called into the engine for the work of samples that were
  /// not script, by sample count.
  final Map<String, int> bridges = {};

  int get micros => end - start;

  /// The entries and functions most samples ran, for STALL_DETAIL.
  List<String> detail(int count) => [
    for (final (map, label) in [
      (entries, 'entry '),
      (bridges, 'bridge '),
      (functions, ''),
    ])
      for (final MapEntry(key: name, value: samples)
          in (map.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
              .take(count))
        '$samples  $label$name',
  ];

  /// The stage most samples fell in.
  String get stage {
    var best = 'unsampled';
    var most = 0;
    for (final MapEntry(key: stage, value: count) in samples.entries) {
      if (count <= most) continue;
      most = count;
      best = stage;
    }
    return best;
  }

  /// Every stage with its share of the samples, the largest first.
  String get stages {
    final total = samples.values.fold(0, (sum, count) => sum + count);
    if (total == 0) return '-';
    final ordered = samples.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final MapEntry(key: stage, value: count) in ordered)
        '$stage:${(100 * count / total).round()}%',
    ].join(',');
  }
}

/// The gaps between the ticks of a 1 ms timer.
final class _Blocks {
  Timer? _timer;
  var _last = 0;
  final List<_Block> _held = [];

  void start() {
    _last = developer.Timeline.now;
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) => _tick());
  }

  void _tick() {
    final now = developer.Timeline.now;
    if (now - _last > 4000) _held.add(_Block(_last, now));
    _last = now;
  }

  List<_Block> stop() {
    _timer?.cancel();
    _tick();
    if (_held.isEmpty) _held.add(_Block(_last, _last));
    return _held;
  }
}

/// Names the stage of a block from the CPU profiler's samples, read through
/// this isolate's VM service (`flutter test --enable-vmservice`).
final class _Samples {
  _Samples(this._service, this._isolate);

  final vms.VmService _service;
  final String _isolate;

  static Future<_Samples?> connect() async {
    final info = await developer.Service.controlWebServer(enable: true);
    final uri = info.serverUri;
    final isolate = developer.Service.getIsolateId(Isolate.current);
    if (uri == null || isolate == null) return null;
    final service = await vmServiceConnectUri(
      uri.replace(scheme: 'ws', path: '${uri.path}ws').toString(),
    );
    await service.setFlag('profile_period', '250');
    return _Samples(service, isolate);
  }

  Future<void> clear() => _service.clearCpuSamples(_isolate);

  /// Names [blocks] from one read of the samples taken over them all.
  Future<void> name(List<_Block> blocks) async {
    if (blocks.isEmpty) return;
    final sorted = [...blocks]..sort((a, b) => a.start.compareTo(b.start));
    final from = sorted.first.start;
    final to = sorted.fold(from, (last, block) => math.max(last, block.end));
    if (to <= from) return;
    final samples = await _service.getCpuSamples(_isolate, from, to - from);
    final functions = samples.functions ?? const <vms.ProfileFunction>[];
    final stageOf = [for (final function in functions) _stageOf(function)];
    final names = [for (final function in functions) _short(function)];
    final engine = [for (final function in functions) _isEngine(function)];
    final script = [
      for (final function in functions)
        (function.resolvedUrl ?? '').contains('/packages/fluffy_js/'),
    ];
    final list = [...?samples.samples]
      ..sort((a, b) => (a.timestamp ?? 0).compareTo(b.timestamp ?? 0));
    var next = 0;
    for (final block in sorted) {
      while (next < list.length && (list[next].timestamp ?? 0) < block.start) {
        next++;
      }
      for (var index = next; index < list.length; index++) {
        final sample = list[index];
        if ((sample.timestamp ?? 0) > block.end) break;
        _add(block, sample, stageOf, names, engine, script);
      }
    }
  }

  static void _add(
    _Block block,
    vms.CpuSample sample,
    List<String?> stageOf,
    List<String> names,
    List<bool> engine,
    List<bool> script,
  ) {
    final stage = _sampleStage(sample, stageOf);
    block.samples[stage] = (block.samples[stage] ?? 0) + 1;
    final stack = sample.stack ?? const <int>[];
    if (stack.isEmpty) return;
    // What no stage claims is shown with the VM's tag and its nearest
    // callers, engine or not.
    final unclaimed = stage == 'other';
    final caller = stack
        .skip(1)
        .where((frame) => unclaimed || engine[frame])
        .take(switch (unclaimed) {
          true => 4,
          false => 2,
        });
    final tag = switch (unclaimed) {
      true => ' [${sample.vmTag}/${stack.length}]',
      false => '',
    };
    final key = [
      '$stage$tag: ${names[stack.first]}',
      for (final frame in caller) names[frame],
    ].join(' < ');
    block.functions[key] = (block.functions[key] ?? 0) + 1;
    // The outermost engine calls: the task or frame the work ran under.
    final outer = stack.reversed.where((frame) => engine[frame]).take(9);
    final entry = [for (final frame in outer) names[frame]].join(' > ');
    block.entries[entry] = (block.entries[entry] ?? 0) + 1;
    // Where script handed work to the engine, for work a script forced:
    // the first engine call below the outermost script frames.
    final forced = stage != 'script-run' && stage != 'script-compile';
    var jsFrame = -1;
    for (final frame in stack.reversed) {
      if (!forced) break;
      if (script[frame]) {
        jsFrame = frame;
        continue;
      }
      if (jsFrame < 0 || !engine[frame]) continue;
      final bridge = '${names[jsFrame]} -> ${names[frame]}';
      block.bridges[bridge] = (block.bridges[bridge] ?? 0) + 1;
      break;
    }
  }

  static String _short(vms.ProfileFunction function) {
    final file = (function.resolvedUrl ?? '').split('/').last;
    final ref = function.function;
    final name = switch (ref) {
      final vms.FuncRef named => switch (named.owner) {
        final vms.ClassRef owner => '${owner.name}.${named.name}',
        _ => named.name ?? '',
      },
      _ => '$ref',
    };
    return '$name@$file';
  }

  static bool _isEngine(vms.ProfileFunction function) {
    final url = function.resolvedUrl ?? '';
    return url.contains('/packages/fluffy_') ||
        url.contains('/packages/lumide_html_preview/');
  }

  Future<void> close() => _service.dispose();

  static String _sampleStage(vms.CpuSample sample, List<String?> stageOf) {
    final tag = sample.vmTag ?? '';
    if (tag.startsWith('GC')) return 'gc';
    for (final frame in sample.stack ?? const <int>[]) {
      if (stageOf[frame] case final stage?) return stage;
    }
    return 'other';
  }

  static const List<(String, String)> _rules = [
    ('fluffy_render/lib/src/paint/', 'paint'),
    ('fluffy_render/lib/src/svg/', 'paint'),
    ('fluffy_render/lib/src/text/', 'layout'),
    ('fluffy_render/lib/src/layout/', 'layout'),
    ('fluffy_render/lib/src/animation/', 'style'),
    ('fluffy_css/lib/src/parsing/', 'sheet-parse'),
    ('fluffy_css/lib/', 'style'),
    ('fluffy_svg/lib/', 'image/font'),
    ('fluffy_js/lib/src/lexer/', 'script-compile'),
    ('fluffy_js/lib/src/parser/', 'script-compile'),
    ('fluffy_js/lib/src/compiler/', 'script-compile'),
    ('fluffy_js/lib/src/compile/', 'script-compile'),
    ('fluffy_js/lib/', 'script-run'),
    ('fluffy_html/lib/', 'html-parse'),
    ('lumide_html_preview/lib/src/fonts/', 'image/font'),
    ('lumide_html_preview/lib/src/session/shared_images', 'image/font'),
    ('lumide_html_preview/lib/src/session/preview_images', 'image/font'),
    ('lumide_html_preview/lib/src/canvas/', 'script-run'),
    ('dart-sdk/lib/convert/', 'decode'),
  ];

  static String? _stageOf(vms.ProfileFunction function) {
    final url = function.resolvedUrl ?? '';
    final ref = function.function;
    final name = switch (ref) {
      final vms.FuncRef named => named.name ?? '',
      _ => '',
    };
    final isUi = url.startsWith('dart:ui') || url.contains('/lib/ui/');
    if (isUi) {
      if (name.contains('Paragraph')) return 'layout';
      if (name.contains('Codec') || name.contains('ImageDescriptor')) {
        return 'image/font';
      }
      if (name.contains('Font')) return 'image/font';
      return 'paint';
    }
    for (final (path, stage) in _rules) {
      if (url.contains(path)) return stage;
    }
    return null;
  }
}
