// Loads a saved page's scripts in a DomHarness again and again and reports
// the script time of each load, for profiling the interpreter on real pages.
//
//   dart run tool/page_bench.dart PAGE [--rounds=N] [--profile] [--json] [--cold]
//   dart compile exe tool/page_bench.dart -o /tmp/page_bench && /tmp/page_bench PAGE
//
// PAGE is a folder holding `index.html`, or an HTML file, with the files it
// names beside it, as the bench corpus saves them. `--json` prints one line
// per page instead of text. The first round compiles every script; later rounds take the
// compiled code from the interpreter's cache, as a warm reload does, so the
// best of them is mostly execution. `--profile` samples the CPU over the
// later rounds through the VM service (JIT only) and prints the hottest
// functions. The shipped app is compiled ahead of time; the JIT run shows
// what the bench's `flutter test` runner does. `--cold` skips the JIT warm-up
// the bench does first, so the first round is what a first visit costs in a
// fresh process: in the JIT that is mostly the compiler warming up (github.com's
// scripts took 7 s there and 0.66 s compiled ahead of time).
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:vm_service/vm_service.dart' as vms;
import 'package:vm_service/vm_service_io.dart';

Future<void> main(List<String> args) async {
  final dirs = [
    for (final arg in args)
      if (!arg.startsWith('--')) arg,
  ];
  var rounds = 8;
  var profile = false;
  var verbose = false;
  var json = false;
  var cold = false;
  for (final arg in args) {
    if (arg.startsWith('--rounds=')) rounds = int.parse(arg.substring(9));
    if (arg == '--profile') profile = true;
    if (arg == '--verbose') verbose = true;
    if (arg == '--json') json = true;
    if (arg == '--cold') cold = true;
  }
  if (!cold) JitWarmUp.run();
  for (final page in dirs) {
    final isFile = FileSystemEntity.isFileSync(page);
    final dir = switch (isFile) {
      true => File(page).parent.path,
      false => page,
    };
    final html = File(switch (isFile) {
      true => page,
      false => '$dir/index.html',
    }).readAsStringSync();
    final files = <String, String?>{};
    String? resolve(String src) => files.putIfAbsent(src, () {
      final uri = Uri.parse(src);
      final path = uri.path;
      final name = Uri.decodeComponent(
        path.substring(path.lastIndexOf('/') + 1),
      );
      // Saved pages keep a query in the file name, as `main.js?from=x`.
      for (final candidate in [
        if (uri.hasQuery) '$name?${Uri.decodeComponent(uri.query)}',
        name,
      ]) {
        final file = File('$dir/$candidate');
        if (file.existsSync()) return file.readAsStringSync();
      }
      return null;
    });

    double loadOnce({bool showReports = false}) {
      final dom = DomHarness(html, baseUrl: 'http://bench.local/');
      dom.runtime.resolveScript = resolve;
      final watch = Stopwatch()..start();
      dom.load();
      for (var step = 0; step < 20; step++) {
        dom.advance(16);
      }
      watch.stop();
      if (showReports) {
        for (final report in dom.reports.take(5)) {
          stdout.writeln('report: ${report.split('\n').first}');
        }
      }
      return watch.elapsedMicroseconds / 1000;
    }

    final first = loadOnce(showReports: !json);
    final times = <double>[];
    final sampler = switch (profile) {
      true => await _Sampler.begin(),
      false => null,
    };
    for (var round = 0; round < rounds; round++) {
      final ms = loadOnce();
      times.add(ms);
      if (verbose) stdout.writeln('round $round: ${ms.toStringAsFixed(1)} ms');
    }
    final ordered = [...times];
    times.sort();
    if (json) {
      stdout.writeln(
        jsonEncode({
          'page': page,
          'first_ms': first,
          'best_ms': times.first,
          'median_ms': times[times.length ~/ 2],
          'rounds_ms': ordered,
        }),
      );
      continue;
    }
    stdout.writeln(
      '$page: first ${first.toStringAsFixed(1)} ms, best '
      '${times.first.toStringAsFixed(1)} ms, median '
      '${times[times.length ~/ 2].toStringAsFixed(1)} ms',
    );
    await sampler?.report();
  }
}

/// CPU samples of this isolate from [start] on, through its own VM service.
final class _Sampler {
  _Sampler(this.service, this.isolate, this.start);

  final vms.VmService service;
  final String isolate;
  final int start;

  static Future<_Sampler?> begin() async {
    final info = await Service.controlWebServer(enable: true);
    final uri = info.serverUri;
    final isolate = Service.getIsolateId(Isolate.current);
    if (uri == null || isolate == null) return null;
    final service = await vmServiceConnectUri(
      uri.replace(scheme: 'ws', path: '${uri.path}ws').toString(),
    );
    return _Sampler(service, isolate, Timeline.now);
  }

  Future<void> report() async {
    final samples = await service.getCpuSamples(
      isolate,
      start,
      Timeline.now - start,
    );
    final functions = samples.functions ?? const [];
    final list = samples.samples ?? const [];
    final self = <String, int>{};
    final total = <String, int>{};
    String name(int index) {
      final ref = functions[index].function;
      if (ref is vms.FuncRef) {
        final owner = ref.owner;
        final cls = switch (owner) {
          final vms.ClassRef type => '${type.name}.',
          _ => '',
        };
        return '$cls${ref.name}';
      }
      return '$ref';
    }

    final callers = <String, Map<String, int>>{};
    for (final sample in list) {
      final stack = sample.stack;
      if (stack == null || stack.isEmpty) continue;
      final top = name(stack.first);
      self[top] = (self[top] ?? 0) + 1;
      if (stack.length > 1) {
        final caller = name(stack[1]);
        final counts = callers[top] ??= {};
        counts[caller] = (counts[caller] ?? 0) + 1;
      }
      for (final function in {for (final index in stack) name(index)}) {
        total[function] = (total[function] ?? 0) + 1;
      }
    }
    void print(String title, Map<String, int> counts, int limit) {
      stdout.writeln('--- $title (${list.length} samples)');
      final ranked = counts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final entry in ranked.take(limit)) {
        final percent = (entry.value * 100 / list.length).toStringAsFixed(1);
        stdout.writeln('${percent.padLeft(6)}%  ${entry.key}');
      }
    }

    print('self', self, 40);
    stdout.writeln('--- callers of the hottest');
    final hottest = self.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final MapEntry(key: function) in hottest.take(10)) {
      final ranked = (callers[function] ?? const {}).entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final shown = ranked
          .take(4)
          .map((entry) => '${entry.key} ${entry.value}');
      stdout.writeln('$function <- ${shown.join(', ')}');
    }
    print('inclusive', total, 120);
    await service.dispose();
  }
}
