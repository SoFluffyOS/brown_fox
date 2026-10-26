// The engine's side of tool/line_probe.sh: lays out each probe page at
// Chrome's headless window, reads its geometry with the same probe.js and
// compares every value with Chrome's recorded answer.
//   PROBE_DIR    tool/line_probe     PROBE_PAGES  pages, comma-separated
//   PROBE_SHOW=1 lists the values further off than half a pixel
//   PROBE_OUT    folder to write the engine's answers into
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'shot_fonts.dart';

/// Values within half a pixel and within one, of all compared.
final class _Tally {
  var half = 0;
  var one = 0;
  var total = 0;

  void add(double off) {
    total++;
    if (off <= 0.5) half++;
    if (off <= 1) one++;
  }

  void addAll(_Tally other) {
    half += other.half;
    one += other.one;
    total += other.total;
  }

  @override
  String toString() =>
      '$half/$total within 0.5px, $one/$total within 1px '
      '(${(100 * half / total).toStringAsFixed(1)}%, '
      '${(100 * one / total).toStringAsFixed(1)}%)';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final dir = env['PROBE_DIR'];
  testWidgets('line geometry against Chrome', (tester) async {
    if (dir == null) {
      markTestSkipped('PROBE_DIR is not set');
      return;
    }
    await tester.runAsync(() async {
      await loadShotFonts();
      final reader = File('$dir/probe.js').readAsStringSync();
      final pages = (env['PROBE_PAGES'] ?? '').split(',');
      final show = env['PROBE_SHOW'] == '1';
      final outDir = env['PROBE_OUT'];
      final vertical = _Tally();
      final horizontal = _Tally();
      var missing = 0;
      for (final page in pages) {
        final chromeFile = File('$dir/chrome/$page.json');
        if (!chromeFile.existsSync()) {
          stdout.writeln('PROBE $page: no Chrome answers, run with --chrome');
          continue;
        }
        final chrome = jsonDecode(chromeFile.readAsStringSync()) as Map;
        final engine = _measure('$dir/pages/$page.html', reader);
        if (outDir != null) {
          Directory(outDir).createSync(recursive: true);
          File('$outDir/$page.json').writeAsStringSync(jsonEncode(engine));
        }
        final pageVertical = _Tally();
        final pageHorizontal = _Tally();
        var pageMissing = 0;
        for (final MapEntry(:key, :value) in chrome.entries) {
          final theirs = (value as List).cast<List>();
          final ours = switch (engine[key]) {
            final List list => list.cast<List>(),
            _ => const <List>[],
          };
          if (ours.length != theirs.length) {
            pageMissing++;
            if (show) {
              stdout.writeln(
                'OFF $page $key count chrome $theirs engine $ours',
              );
            }
            continue;
          }
          for (var index = 0; index < theirs.length; index++) {
            for (var axis = 0; axis < 4; axis++) {
              final want = (theirs[index][axis] as num).toDouble();
              final got = (ours[index][axis] as num).toDouble();
              final off = (want - got).abs();
              final isVertical = axis == 1 || axis == 3;
              switch (isVertical) {
                case true:
                  pageVertical.add(off);
                case false:
                  pageHorizontal.add(off);
              }
              if (show && isVertical && off > 0.5) {
                stdout.writeln(
                  'OFF $page $key[$index] ${'xywh'[axis]} '
                  'chrome $want engine $got',
                );
              }
            }
          }
        }
        stdout.writeln(
          'PROBE $page vertical $pageVertical; horizontal $pageHorizontal; '
          '$pageMissing of ${chrome.length} with another number of rects',
        );
        vertical.addAll(pageVertical);
        horizontal.addAll(pageHorizontal);
        missing += pageMissing;
      }
      if (vertical.total == 0) return;
      stdout.writeln(
        'PROBE all vertical $vertical; horizontal $horizontal; '
        '$missing with another number of rects',
      );
    });
  });
}

/// Lays out the page at [path] with [reader] added and returns its answers.
Map<String, Object?> _measure(String path, String reader) {
  final html =
      File(
        path,
      ).readAsStringSync().replaceFirst(
        '</body>',
        '<script>$reader</script></body>',
      );
  final session = PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: path,
    fonts: shotFontResolver(),
  );
  try {
    session.document.pump(800, 600);
    session.reload(html);
    session.document.pump(800, 600);
    final runtime = session.runtime;
    if (runtime == null) return const {};
    runtime.runScript('window.__probeOut = window.__lineProbe();');
    final value = runtime.vm.globalObject.lookup('__probeOut');
    return (jsonDecode(runtime.vm.toStringValue(value)) as Map).cast();
  } finally {
    session.dispose();
  }
}
