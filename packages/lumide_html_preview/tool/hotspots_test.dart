// Samples the CPU while a scenario loops on a saved page and prints the
// hottest functions. PROFILE_HTML is the page, PROFILE_SCENARIO one of
// edit, scroll, layout, coldlayout, viewportlayout, resize, toggle, paintall, click, animate, style, reload, sheetadd, reloadframe, cold, state, load, pagereload or firstframe,
// PROFILE_FONTS=1 shapes real fonts, PROFILE_RELOADS loads the page again
// that many times first, PROFILE_SECONDS the
// sampling time, PROFILE_TOP how many functions the inclusive list shows
// (default 90). The state scenario flips :hover and :active on the element
// with id `go` and its ancestors.
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:vm_service/vm_service.dart' as vms;
import 'package:vm_service/vm_service_io.dart';

import 'all_extensions.dart';
import 'real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['PROFILE_HTML'];
  testWidgets('hotspots', (tester) async {
    if (html == null) {
      markTestSkipped('PROFILE_HTML is not set');
      return;
    }
    await tester.runAsync(() async {
      final realFonts = env['PROFILE_FONTS'] == '1';
      if (realFonts) await loadRealFonts();
      final scenario = env['PROFILE_SCENARIO'] ?? 'edit';
      final seconds = int.parse(env['PROFILE_SECONDS'] ?? '4');
      const width = 1280.0;
      const height = 900.0;
      final source = File(html).readAsStringSync();
      PreviewSession open({bool laidOut = true}) {
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: html,
          extensions: allScriptExtensions,
          fonts: switch (realFonts) {
            true => FontResolver(),
            false => FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
          },
        );
        // The view gives the session its size before the page loads, so
        // the page is styled for it once.
        session.document.pump(width, height);
        session.reload(source);
        if (laidOut) session.document.pump(width, height);
        return session;
      }

      final session = open();
      // PROFILE_RELOADS loads the page again that many times first, as
      // edits to its file do.
      for (
        var reload = 0;
        reload < int.parse(env['PROFILE_RELOADS'] ?? '0');
        reload++
      ) {
        session.reload(source);
        session.document.pump(width, height);
      }
      if (scenario == 'memory') {
        final info = await Service.controlWebServer(enable: true);
        final uri = info.serverUri;
        final isolate = Service.getIsolateId(Isolate.current);
        if (uri == null || isolate == null) return;
        final service = await vmServiceConnectUri(
          uri.replace(scheme: 'ws', path: '${uri.path}ws').toString(),
        );
        await service.getAllocationProfile(isolate, gc: true);
        final usage = await service.getMemoryUsage(isolate);
        stdout.writeln(
          'HOT heap=${(usage.heapUsage ?? 0) ~/ 1048576}MB '
          'external=${(usage.externalUsage ?? 0) ~/ 1048576}MB '
          'nodes=${session.document.arena.length} '
          'rss=${ProcessInfo.currentRss ~/ 1048576}MB',
        );
        final profile = await service.getAllocationProfile(isolate);
        // What closing the page frees, class by class: the page's own
        // structures, apart from what the process keeps.
        session.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final closed = await service.getAllocationProfile(isolate, gc: true);
        final after = {
          for (final member in [...?closed.members])
            member.classRef?.id: member,
        };
        int bytesFreed(vms.ClassHeapStats member) =>
            (member.bytesCurrent ?? 0) -
            (after[member.classRef?.id]?.bytesCurrent ?? 0);
        final members = [...?profile.members]
          ..sort((a, b) => bytesFreed(b).compareTo(bytesFreed(a)));
        final freed = members.fold<int>(
          0,
          (sum, member) => sum + bytesFreed(member),
        );
        stdout.writeln(
          'HOT page holds ${(freed / 1048576).toStringAsFixed(1)}MB',
        );
        for (final member in members.take(40)) {
          final count =
              (member.instancesCurrent ?? 0) -
              (after[member.classRef?.id]?.instancesCurrent ?? 0);
          stdout.writeln(
            'HOT ${(bytesFreed(member) / 1048576).toStringAsFixed(2)}MB '
            '$count ${member.classRef?.name}',
          );
        }
        await service.dispose();
        return;
      }
      final document = session.document;
      document.styles.matchByChain = env['PROFILE_CHAIN'] != '0';
      final arena = document.arena;
      var textNode = DocumentArena.noNode;
      for (var node = arena.length ~/ 2; node < arena.length; node++) {
        if (arena.tagAtom[node] == Atoms.text &&
            arena.textOf(node).trim().length > 8) {
          textNode = node;
          break;
        }
      }
      var target = DocumentArena.noNode;
      var counter = 0;
      var pumpMicros = 0;
      var scriptMicros = 0;
      var animationClock = 0.0;
      var paintMicros = 0;
      var paintDraws = 0;
      var paintBuilt = 0;
      var paintRuns = 0;
      final painter = HtmlPainter(document);
      void paint(double top) {
        final recorder = ui.PictureRecorder();
        painter.paint(
          ui.Canvas(recorder),
          ui.Rect.fromLTWH(0, top, width, height),
        );
        recorder.endRecording().dispose();
      }

      void step() {
        switch (scenario) {
          case 'edit':
            arena.textOverrides[textNode] = 'edited text ${counter++}';
            arena.markDirty(textNode, DirtyFlags.all);
            arena.markDirty(arena.parentIdx[textNode], DirtyFlags.all);
            final pumpWatch = Stopwatch()..start();
            document.pump(width, height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
            paint(0);
          case 'scroll':
            final range = document.layout.documentHeight - height;
            paint((counter++ * 97) % (range > 0 ? range : 1));
          case 'layout':
            document.layout.store.invalidateAll();
            document.layout.layoutDocument(width, height);
          case 'coldlayout':
            // Nothing shaped before is remembered, as on a page just opened.
            document.layout.scripts.clear();
            document.layout.store.invalidateAll();
            document.layout.layoutDocument(width, height);
          case 'viewportlayout':
            // As coldlayout, for the view and the margin past it only.
            document.layout.scripts.clear();
            document.layout.store.invalidateAll();
            document.layout.layoutDocument(
              width,
              height,
              until: height * (1 + FluffyDocument.aheadScreens),
            );
          case 'resize':
            // The view resized 10 px a step, 100 px in and back out, as a
            // split pane dragged by its divider.
            final phase = (counter++) % 20;
            final inward = switch (phase < 10) {
              true => phase + 1,
              false => 19 - phase,
            };
            final pumpWatch = Stopwatch()..start();
            document.pump(width - inward * 10, height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
          case 'click':
            // The page's own click handler on #bench-btn, then the frame:
            // styles, layout and paint, as a click on the page costs.
            final scriptWatch = Stopwatch()..start();
            session.runtime?.runScript(
              'document.getElementById("bench-btn").onclick();',
              name: 'click',
            );
            scriptMicros += scriptWatch.elapsedMicroseconds;
            final pumpWatch = Stopwatch()..start();
            document.pump(width, height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
            final paintWatch = Stopwatch()..start();
            paint(0);
            paintMicros += paintWatch.elapsedMicroseconds;
          case 'animate':
            // One frame of a running animation: advance the clock, restyle
            // what moved, lay out if needed and record the paint.
            animationClock += 16.7;
            final scriptWatch = Stopwatch()..start();
            document.animations.tick(animationClock);
            scriptMicros += scriptWatch.elapsedMicroseconds;
            final pumpWatch = Stopwatch()..start();
            document.pump(width, height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
            final paintWatch = Stopwatch()..start();
            paint(0);
            paintMicros += paintWatch.elapsedMicroseconds;
          case 'toggle':
            // A class on the body whose rules touch most of the page, then
            // styles and layout, as the benchmark's class toggle does.
            session.runtime?.runScript(
              'document.body.classList.toggle("bench-toggle");',
              name: 'toggle',
            );
            final pumpWatch = Stopwatch()..start();
            document.pump(width, height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
          case 'style':
            document.styles.resolveAll();
          case 'reload':
            // As a sheet that arrives, or one a script adds, does.
            document.reloadStyles();
          case 'sheetadd':
            // As a script that adds a small sheet does: every sheet is read
            // again and the page restyled.
            document.extraSheets
              ..clear()
              ..add('.bench-sheet-${counter++} { color: red }');
            document.reloadStyles();
          case 'reloadframe':
            document.reloadStyles();
            document.pump(width, height, visibleBottom: height);
          case 'state':
            // A press and release on one element: hover and active flip on it
            // and its ancestors, as the pointer's chain does, so the whole
            // page is restyled.
            if (target == DocumentArena.noNode) {
              target = arena.elementById(arena.atoms.intern('go'));
            }
            var cursor = target;
            while (cursor != DocumentArena.noNode) {
              arena.stateFlags[cursor] ^= StateFlags.hover | StateFlags.active;
              arena.markDirty(cursor, DirtyFlags.style);
              cursor = arena.parentIdx[cursor];
            }
            document.styles.resolveDirty();
          case 'cold':
            // A stylesheet change: the rule index and every cache start over.
            final quirks = document.styles.quirksMode;
            document.styles.quirksMode = !quirks;
            document.styles.quirksMode = quirks;
            document.styles.resolveAll();
          case 'load':
            open().dispose();
          case 'pagereload':
            // The page loaded again in the session that shows it, as an
            // edit to its file reloads the preview.
            session.reload(source);
            final reloaded = session.document;
            final pumpWatch = Stopwatch()..start();
            reloaded.pump(width, height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
            final recorder = ui.PictureRecorder();
            HtmlPainter(reloaded).paint(
              ui.Canvas(recorder),
              const ui.Rect.fromLTWH(0, 0, width, height),
            );
            recorder.endRecording().dispose();
          case 'paintall':
            // A page just loaded and laid out in full, recorded whole by a
            // new painter, as a document view's first frame records it.
            final fresh = open();
            final engine = fresh.document.layout;
            final drawsBefore = LaidParagraph.draws;
            final builtBefore = engine.inline.paragraphsBuilt;
            final paintWatch = Stopwatch()..start();
            final recorder = ui.PictureRecorder();
            engine.paragraphs.pass(
              () => HtmlPainter(fresh.document).paint(
                ui.Canvas(recorder),
                ui.Rect.fromLTWH(0, 0, width, engine.documentHeight),
              ),
            );
            recorder.endRecording().dispose();
            paintMicros += paintWatch.elapsedMicroseconds;
            paintDraws += LaidParagraph.draws - drawsBefore;
            paintBuilt += engine.inline.paragraphsBuilt - builtBefore;
            paintRuns += engine.pictures.length;
            fresh.dispose();
          case 'coldpaint':
            // A page just laid out in full, its view recorded by a new
            // painter, as the benchmark's paint phase does.
            final fresh = open();
            final freshPainter = HtmlPainter(fresh.document);
            final paintWatch = Stopwatch()..start();
            final recorder = ui.PictureRecorder();
            freshPainter.paint(
              ui.Canvas(recorder),
              const ui.Rect.fromLTWH(0, 0, width, height),
            );
            recorder.endRecording().dispose();
            paintMicros += paintWatch.elapsedMicroseconds;
            fresh.dispose();
          case 'firstframe':
            // A page just loaded, its first frame: the view and the margin
            // past it, styled and laid out from nothing.
            final fresh = open(laidOut: false);
            final pumpWatch = Stopwatch()..start();
            fresh.document.pump(width, height, visibleBottom: height);
            pumpMicros += pumpWatch.elapsedMicroseconds;
            fresh.dispose();
        }
      }

      if (scenario == 'toggle') {
        session.runtime?.runScript(
          'var __s=document.createElement("style");'
          '__s.textContent=".bench-toggle p,.bench-toggle li,.bench-toggle div,'
          '.bench-toggle span{padding-left:1px}.bench-toggle a{color:#c00}";'
          '(document.head||document.documentElement).appendChild(__s);'
          'var __d=document.createElement("div");__d.id="__bench_host";'
          'document.body.appendChild(__d);',
          name: 'setup',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        document.pump(width, height);
        // The benchmark's five markup edits come before its toggles.
        for (var edit = 0; edit < 5; edit++) {
          session.runtime?.runScript(
            'var __h=document.getElementById("__bench_host");var __m="";'
            'for(var __i=0;__i<200;__i++)__m+="<p class=\\"b"+(__i%5)+"\\">row "+__i+'
            '" <b>bold</b> <a href=\\"#\\">link</a></p>";__h.innerHTML=__m;',
            name: 'edit',
          );
          document.pump(width, height);
        }
      }
      for (var warm = 0; warm < 20; warm++) {
        step();
      }
      final info = await Service.controlWebServer(enable: true);
      final uri = info.serverUri;
      if (uri == null) {
        stdout.writeln('HOT no service');
        return;
      }
      final socket = uri
          .replace(scheme: 'ws', path: '${uri.path}ws')
          .toString();
      final service = await vmServiceConnectUri(socket);
      final isolate = Service.getIsolateId(Isolate.current);
      if (isolate == null) return;
      // With PROFILE_ALLOC=1 the classes allocated most over the sampled
      // iterations are printed too, what the collector spends its time on.
      final allocations = env['PROFILE_ALLOC'] == '1';
      if (allocations) await service.getAllocationProfile(isolate, reset: true);
      final styleBefore = document.styleMicros;
      final layoutBefore = document.layoutMicros;
      final engine = document.layout;
      final blocksBefore = engine.blocksLaidOut;
      final runsBefore = engine.runsLaidOut;
      final reusedBefore = engine.inline.runsReused;
      final start = Timeline.now;
      final watch = Stopwatch()..start();
      var iterations = 0;
      while (watch.elapsed.inSeconds < seconds) {
        step();
        iterations++;
      }
      final span = Timeline.now - start;
      stdout.writeln(
        'HOT per iteration blocks='
        '${(engine.blocksLaidOut - blocksBefore) ~/ iterations} '
        'runs=${(engine.runsLaidOut - runsBefore) ~/ iterations} '
        'kept=${(engine.inline.runsReused - reusedBefore) ~/ iterations}',
      );
      stdout.writeln(
        'HOT per iteration styleMs='
        '${((document.styleMicros - styleBefore) / iterations / 1000).toStringAsFixed(3)} '
        'layoutMs='
        '${((document.layoutMicros - layoutBefore) / iterations / 1000).toStringAsFixed(3)}',
      );
      stdout.writeln(
        'HOT script=${scriptMicros / iterations / 1000}ms '
        'pump=${pumpMicros / iterations / 1000}ms '
        'paint=${paintMicros / iterations / 1000}ms draws=${paintDraws ~/ (iterations + 20)} built=${paintBuilt ~/ (iterations + 20)} recorded=${paintRuns ~/ (iterations + 20)} (per iteration, warmup included)',
      );
      stdout.writeln(
        'HOT scenario=$scenario iterations=$iterations '
        'perIteration=${(watch.elapsedMicroseconds / iterations / 1000).toStringAsFixed(3)}ms',
      );
      if (allocations) {
        final profile = await service.getAllocationProfile(isolate);
        final members = [...?profile.members]
          ..sort(
            (a, b) =>
                (b.accumulatedSize ?? 0).compareTo(a.accumulatedSize ?? 0),
          );
        stdout.writeln('HOT --- allocated per iteration');
        for (final member in members.take(30)) {
          final bytes = (member.accumulatedSize ?? 0) / iterations;
          final count = (member.instancesAccumulated ?? 0) / iterations;
          stdout.writeln(
            'HOT ${(bytes / 1024).toStringAsFixed(0).padLeft(8)} KB '
            '${count.toStringAsFixed(0).padLeft(8)}  ${member.classRef?.name}',
          );
        }
      }
      final samples = await service.getCpuSamples(isolate, start, span);
      final functions = samples.functions ?? const [];
      final list = samples.samples ?? const [];
      final self = <int, int>{};
      final total = <int, int>{};
      for (final sample in list) {
        final stack = sample.stack;
        if (stack == null || stack.isEmpty) continue;
        self[stack.first] = (self[stack.first] ?? 0) + 1;
        for (final function in stack.toSet()) {
          total[function] = (total[function] ?? 0) + 1;
        }
      }
      String name(int index) {
        final ref = functions[index].function;
        if (ref is vms.FuncRef) {
          final owner = ref.owner;
          final cls = owner is vms.ClassRef ? '${owner.name}.' : '';
          return '$cls${ref.name}';
        }
        return '$ref';
      }

      void top(String title, Map<int, int> counts, int limit) {
        stdout.writeln('HOT --- $title (${list.length} samples)');
        final ranked = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        for (final entry in ranked.take(limit)) {
          final percent = (entry.value * 100 / list.length).toStringAsFixed(1);
          stdout.writeln('HOT ${percent.padLeft(5)}%  ${name(entry.key)}');
        }
      }

      var nativeSelf = 0;
      var dartSelf = 0;
      self.forEach((function, count) {
        switch (name(function).startsWith('[NativeFunction')) {
          case true:
            nativeSelf += count;
          case false:
            dartSelf += count;
        }
      });
      stdout.writeln(
        'HOT self split: dart $dartSelf native $nativeSelf of ${list.length}',
      );
      top('self', self, 25);
      top('inclusive', total, int.parse(env['PROFILE_TOP'] ?? '90'));
      await service.dispose();
      session.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
