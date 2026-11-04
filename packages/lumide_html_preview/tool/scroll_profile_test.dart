// Scrolls a saved page in an HtmlView as the browser bench does: the page
// just opened, 60 frames from top to bottom a frame apart, timed per frame,
// ROUNDS times on fresh sessions, sampling the CPU over the frames after the
// first round. PROFILE_HTML is the page.
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:vm_service/vm_service.dart' as vms;
import 'package:vm_service/vm_service_io.dart';

import 'all_extensions.dart';
import 'real_fonts.dart';

void main() {
  final env = Platform.environment;
  final html = env['PROFILE_HTML'];
  testWidgets('scroll profile', (tester) async {
    if (html == null) return;
    await tester.runAsync(loadRealFonts);
    const width = 1280.0;
    const height = 900.0;
    tester.view
      ..physicalSize = const Size(width, height)
      ..devicePixelRatio = 1;
    final rounds = int.parse(env['ROUNDS'] ?? '6');
    final source = File(html).readAsStringSync();
    final costs = <double>[];
    vms.VmService? service;
    String? isolate;
    var start = 0;
    for (var round = 0; round < rounds; round++) {
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: html,
        extensions: allScriptExtensions,
        fonts: FontResolver(),
      )..reload(source);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: HtmlView(
            document: session.document,
            controller: session.controller,
          ),
        ),
      );
      await tester.pump();
      final controller = session.controller;
      controller.scrollTo(0);
      await tester.pump();
      final range = controller.maxScroll;
      if (round == 1) {
        await tester.runAsync(() async {
          final info = await Service.controlWebServer(enable: true);
          final uri = info.serverUri;
          isolate = Service.getIsolateId(Isolate.current);
          if (uri == null) return;
          service = await vmServiceConnectUri(
            uri.replace(scheme: 'ws', path: '${uri.path}ws').toString(),
          );
          start = Timeline.now;
        });
      }
      for (var frame = 1; frame <= 60; frame++) {
        await tester.binding.delayed(const Duration(microseconds: 16667));
        final watch = Stopwatch()..start();
        controller.scrollTo(frame * range / 60);
        await tester.pump();
        if (round > 0) costs.add(watch.elapsedMicroseconds / 1000);
      }
      stdout.writeln('HOT round $round range=${range.round()}');
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    }
    costs.sort();
    final mean = costs.reduce((a, b) => a + b) / costs.length;
    stdout.writeln(
      'HOT frame mean=${mean.toStringAsFixed(2)}ms '
      'p95=${costs[(costs.length * 0.95).floor()].toStringAsFixed(2)}ms',
    );
    final vm = service;
    final id = isolate;
    if (vm == null || id == null) return;
    await tester.runAsync(() async {
      final samples = await vm.getCpuSamples(id, start, Timeline.now - start);
      final functions = samples.functions ?? const [];
      final list = samples.samples ?? const [];
      final total = <int, int>{};
      final self = <int, int>{};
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

      for (final (title, counts, limit) in [
        ('self', self, 20),
        ('inclusive', total, 110),
      ]) {
        stdout.writeln('HOT === $title (${list.length} samples)');
        final ranked = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        for (final entry in ranked.take(limit)) {
          final percent = (entry.value * 100 / list.length).toStringAsFixed(1);
          stdout.writeln('HOT ${percent.padLeft(5)}%  ${name(entry.key)}');
        }
      }
      await vm.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 8)));
}
