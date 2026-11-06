// Times loading saved pages and measures what they hold, one PERF line per
// page, through tool/perf_sites.sh, which runs each page in its own capped
// process under the bench lock:
//   PERF_HTML  the page            PERF_RUNS  warm loads (default 5)
//   PERF_WARMUP  loads before the warm ones (default 10)
//   PERF_W, PERF_H  the viewport (default 1280 x 800)
// load: reload (parse, sheets, styles, scripts), the first layout and the
// first paint as the view makes its first frame (the view and a margin past
// it laid out, the rest left for idle time), cold (the first in the
// process) and warm (median and best of PERF_RUNS fresh sessions after
// PERF_WARMUP untimed ones), and editReload, the median of PERF_RUNS loads
// in one session, as edits to the file reload the preview. On the first
// page, settled as the screenshots settle it: relayouts as the view at the
// top is resized 10 px a frame 100 px in and back (mean and worst), as its
// frames lay it out, a full layout of the whole page, scroll frames, the
// live heap after a collection with the page open over the process's at
// start (withPageMB), what closing the page frees (heapMB, which work the
// page left running can blur) and the resident set with it open (rssMB);
// peakMB is the process's peak after all the loads. tool/perf_sites.sh
// runs it with the VM service on, which the heap numbers need.
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:vm_service/vm_service.dart' as vms;
import 'package:vm_service/vm_service_io.dart';

import 'all_extensions.dart';
import 'shot_fonts.dart';
import 'shot_settle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['PERF_HTML'];
  testWidgets('perf of a page', (tester) async {
    if (html == null) {
      markTestSkipped('PERF_HTML is not set');
      return;
    }
    final width = double.parse(env['PERF_W'] ?? '1280');
    final height = double.parse(env['PERF_H'] ?? '800');
    final runs = int.parse(env['PERF_RUNS'] ?? '5');
    final warmups = int.parse(env['PERF_WARMUP'] ?? '10');
    await tester.runAsync(() async {
      final memory = await _MemoryProbe.connect();
      final heapStart = await memory?.liveHeap() ?? 0;
      final source = File(html).readAsStringSync();
      // A session the view has given its size, as the preview's is when a
      // page loads into it.
      PreviewSession open() => PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: html,
        extensions: allScriptExtensions,
        fonts: shotFontResolver(),
      )..document.pump(width, height);

      ({double reload, double layout, double paint}) load(
        PreviewSession session,
      ) {
        final watch = Stopwatch()..start();
        session.reload(source);
        final reload = watch.elapsedMicroseconds / 1000;
        watch.reset();
        session.document.pump(width, height, visibleBottom: height);
        final layout = watch.elapsedMicroseconds / 1000;
        watch.reset();
        _paint(session.document, width, 0, height);
        final paint = watch.elapsedMicroseconds / 1000;
        return (reload: reload, layout: layout, paint: paint);
      }

      // The first load of the process is the settled page's: the memory it
      // holds is read before other loads leave anything behind.
      final settled = await _settled(html, source, width, height, runs, memory);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final heapAfter = await memory?.liveHeap() ?? 0;
      final cold = settled.cold;
      // The compiler settles on the hot code over the first loads; the
      // shipped app runs compiled ahead of time, so warm is after them.
      for (var run = 0; run < warmups; run++) {
        final session = open();
        load(session);
        session.dispose();
      }
      final warm = <({double reload, double layout, double paint})>[];
      for (var run = 0; run < runs; run++) {
        final session = open();
        warm.add(load(session));
        session.dispose();
      }
      // A page reloaded in the session that shows it, as an edit to its
      // file reloads the preview.
      final editing = open();
      load(editing);
      final edits = [
        for (var run = 0; run < runs; run++) _total(load(editing)),
      ];
      editing.dispose();
      final totals = [for (final phases in warm) _total(phases)]..sort();
      final median = warm.firstWhere(
        (phases) => _total(phases) == totals[totals.length ~/ 2],
      );
      stdout.writeln(
        'PERF ${_name(html)} nodes=${settled.nodes} '
        'cold=${_ms(_total(cold))} '
        'coldReload=${_ms(cold.reload)} coldLayout=${_ms(cold.layout)} '
        'coldPaint=${_ms(cold.paint)} '
        'warm=${_ms(_total(median))} warmBest=${_ms(totals.first)} '
        'warmReload=${_ms(median.reload)} warmLayout=${_ms(median.layout)} '
        'warmPaint=${_ms(median.paint)} '
        'editReload=${_ms(_median(edits))} '
        '${settled.line} '
        'heapMB=${_mb(settled.heapWith - heapAfter)} '
        'withPageMB=${_mb(settled.heapWith - heapStart)} '
        'processHeapMB=${_mb(heapAfter - heapStart)} '
        'rssMB=${_mb(settled.rss)} peakMB=${_mb(_peakRss())}',
      );
      await memory?.close();
    });
  });
}

double _total(({double reload, double layout, double paint}) phases) =>
    phases.reload + phases.layout + phases.paint;

/// The page loaded (timed: the cold load), settled as the screenshots settle
/// it, timed and measured, then closed; nothing of it outlives the call, so
/// the heap read after it shows what closing it freed.
Future<
  ({
    int nodes,
    String line,
    int heapWith,
    int rss,
    ({double reload, double layout, double paint}) cold,
  })
>
_settled(
  String html,
  String source,
  double width,
  double height,
  int runs,
  _MemoryProbe? memory,
) async {
  final clock = PageClock();
  final session = PreviewSession(
    scriptClock: clock.read,
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: html,
    extensions: allScriptExtensions,
    fonts: shotFontResolver(),
  );
  session.document.pump(width, height);
  final watch = Stopwatch()..start();
  session.reload(source);
  final reload = watch.elapsedMicroseconds / 1000;
  watch.reset();
  session.document.pump(width, height, visibleBottom: height);
  final firstLayout = watch.elapsedMicroseconds / 1000;
  watch.reset();
  _paint(session.document, width, 0, height);
  final firstPaint = watch.elapsedMicroseconds / 1000;
  final cold = (reload: reload, layout: firstLayout, paint: firstPaint);
  await settlePage(
    session,
    width,
    height,
    network: false,
    virtualCapMs: settleClockMs,
    clock: clock,
    wallCapMs: 5000,
  );
  final document = session.document..pump(width, height);
  _paint(document, width, 0, height);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  document.pump(width, height);
  _paint(document, width, 0, height);

  final layout = document.layout;
  final blocksBefore = layout.blocksLaidOut;
  // A divider dragged 100 px in and back out, 10 px a frame.
  final widths = [
    for (var step = 1; step <= 10; step++) width - step * 10,
    for (var step = 9; step >= 0; step--) width - step * 10,
  ];
  final relayouts = [
    for (final frameWidth in widths)
      _timed(
        () => document.pump(frameWidth, height, visibleBottom: height),
      ),
  ];
  final relayoutBlocks = (layout.blocksLaidOut - blocksBefore) / widths.length;
  final fullLayouts = _times(runs, () {
    layout.store.invalidateAll();
    layout.layoutDocument(width, height);
  });
  document.pump(width, height);
  final scroll = _scroll(document, width, height);
  final paints = _times(runs, () => _paint(document, width, 0, height));
  final heapWith = await memory?.liveHeap() ?? 0;
  final usage = await memory?.usage();
  final rss = ProcessInfo.currentRss;
  final nodes = document.arena.length;
  session.dispose();
  final line =
      'relayout=${_ms(_mean(relayouts))} '
      'relayoutWorst=${_ms(relayouts.reduce(math.max))} '
      'relayoutBlocks=${relayoutBlocks.round()} '
      'fullLayout=${_ms(_median(fullLayouts))} '
      'paint=${_ms(_median(paints))} '
      'scrollAvg=${_ms(scroll.average)} scrollWorst=${_ms(scroll.worst)} '
      'scrollFrames=${scroll.frames} '
      'externalMB=${_mb(usage?.externalUsage ?? 0)}';
  return (
    nodes: nodes,
    line: line,
    heapWith: heapWith,
    rss: rss,
    cold: cold,
  );
}

String _name(String html) => File(
  html,
).parent.uri.pathSegments.where((segment) => segment.isNotEmpty).last;

String _ms(double ms) => ms.toStringAsFixed(2);

String _mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);

double _mean(List<double> values) =>
    values.fold(0.0, (sum, value) => sum + value) / values.length;

double _median(List<double> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

List<double> _times(int runs, void Function() body) => [
  for (var run = 0; run < runs; run++) _timed(body),
];

double _timed(void Function() body) {
  final watch = Stopwatch()..start();
  body();
  return watch.elapsedMicroseconds / 1000;
}

/// One painter per document, as the viewport keeps one.
final Expando<HtmlPainter> _painters = Expando('painters');

void _paint(FluffyDocument document, double width, double top, double height) {
  final recorder = ui.PictureRecorder();
  final painter = _painters[document] ??= HtmlPainter(document);
  painter.paint(ui.Canvas(recorder), ui.Rect.fromLTWH(0, top, width, height));
  recorder.endRecording().dispose();
}

/// Frames down the page and back, 40 steps each way after a first pass, the
/// page's own scroller when the root does not scroll.
({double average, double worst, int frames}) _scroll(
  FluffyDocument document,
  double width,
  double height,
) {
  final engine = document.layout;
  final arena = document.arena;
  final docHeight = engine.documentHeight;
  var scroller = -1;
  var reach = 0.0;
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    if (!engine.style(node).clipsContent) continue;
    final range = engine.maxScroll(node).dy;
    if (range <= reach) continue;
    reach = range;
    scroller = node;
  }
  final rootScrolls = docHeight > height * 1.5;
  final range = switch (rootScrolls) {
    true => docHeight - height,
    false => reach,
  };
  if (range <= 0) return (average: 0, worst: 0, frames: 0);
  final step = range / 40;
  var total = 0.0;
  var worst = 0.0;
  var frames = 0;
  for (var pass = 0; pass < 2; pass++) {
    for (var top = 0.0; top <= range; top += step) {
      final ms = _timed(() {
        switch (rootScrolls) {
          case true:
            _paint(document, width, top, height);
          case false:
            engine.setScroll(scroller, 0, top);
            _paint(document, width, 0, height);
        }
      });
      if (pass == 0) continue;
      total += ms;
      frames++;
      if (ms > worst) worst = ms;
    }
  }
  if (!rootScrolls) engine.setScroll(scroller, 0, 0);
  return (average: total / frames, worst: worst, frames: frames);
}

int _peakRss() {
  final status = File('/proc/self/status').readAsLinesSync();
  for (final line in status) {
    if (!line.startsWith('VmHWM:')) continue;
    final kb = int.tryParse(line.split(RegExp(r'\s+'))[1]) ?? 0;
    return kb * 1024;
  }
  return 0;
}

/// The isolate's heap as the VM service reads it.
final class _MemoryProbe {
  _MemoryProbe(this.service, this.isolate);

  final vms.VmService service;
  final String isolate;

  static Future<_MemoryProbe?> connect() async {
    final info = await Service.controlWebServer(enable: true);
    final uri = info.serverUri;
    final isolate = Service.getIsolateId(Isolate.current);
    if (uri == null || isolate == null) return null;
    final service = await vmServiceConnectUri(
      uri.replace(scheme: 'ws', path: '${uri.path}ws').toString(),
    );
    return _MemoryProbe(service, isolate);
  }

  /// Bytes in use after a full collection.
  Future<int> liveHeap() async {
    await service.getAllocationProfile(isolate, gc: true);
    return (await service.getMemoryUsage(isolate)).heapUsage ?? 0;
  }

  Future<vms.MemoryUsage> usage() => service.getMemoryUsage(isolate);

  Future<void> close() => service.dispose();
}
