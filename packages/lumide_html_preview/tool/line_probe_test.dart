// The engine's side of tool/line_probe.sh: lays out each probe page in
// Chrome's headless viewport, reads its geometry with the same probe.js and
// compares every value with Chrome's recorded answer.
// Vertical values are also compared from the top of the case they belong to
// (the element whose id starts the key, as `m12` for `m12a~1`), so one case
// off does not count against every case below it.
//   PROBE_DIR    tool/line_probe     PROBE_PAGES  pages, comma-separated
//   PROBE_SCALE  device scale to lay out at (default 1); Chrome's answers at
//   another scale than 1 are read from chrome/<page>@<scale>x.json
//   PROBE_SHOW=1 lists the vertical values further off than half a pixel,
//   PROBE_SHOW=all the horizontal ones too
//   PROBE_OUT    folder to write the engine's answers into
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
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
      final reader = File('$dir/probe.js').readAsStringSync();
      final pages = (env['PROBE_PAGES'] ?? '').split(',');
      final showAll = env['PROBE_SHOW'] == 'all';
      final show = env['PROBE_SHOW'] == '1' || showAll;
      final outDir = env['PROBE_OUT'];
      final scale = int.tryParse(env['PROBE_SCALE'] ?? '') ?? 1;
      final suffix = switch (scale) {
        1 => '',
        _ => '@${scale}x',
      };
      final vertical = _Tally();
      final relative = _Tally();
      final horizontal = _Tally();
      var missing = 0;
      for (final page in pages) {
        final chromeFile = File('$dir/chrome/$page$suffix.json');
        if (!chromeFile.existsSync()) {
          stdout.writeln('PROBE $page: no Chrome answers, run with --chrome');
          continue;
        }
        final chrome = jsonDecode(chromeFile.readAsStringSync()) as Map;
        final engine = await _measure(
          '$dir/pages/$page.html',
          reader,
          scale.toDouble(),
        );
        if (outDir != null) {
          Directory(outDir).createSync(recursive: true);
          File('$outDir/$page.json').writeAsStringSync(jsonEncode(engine));
        }
        final pageVertical = _Tally();
        final pageRelative = _Tally();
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
          final owner = _caseOf(key as String);
          final theirTop = switch (chrome[owner]) {
            final List rects => ((rects.first as List)[1] as num).toDouble(),
            _ => 0.0,
          };
          final ourTop = switch (engine[owner]) {
            final List rects => ((rects.first as List)[1] as num).toDouble(),
            _ => 0.0,
          };
          for (var index = 0; index < theirs.length; index++) {
            final theirY = (theirs[index][1] as num).toDouble() - theirTop;
            final ourY = (ours[index][1] as num).toDouble() - ourTop;
            pageRelative
              ..add((theirY - ourY).abs())
              ..add(
                ((theirs[index][3] as num) - (ours[index][3] as num))
                    .abs()
                    .toDouble(),
              );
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
              final listed = isVertical || showAll;
              if (show && listed && off > 0.5) {
                stdout.writeln(
                  'OFF $page $key[$index] ${'xywh'[axis]} '
                  'chrome $want engine $got',
                );
              }
            }
          }
        }
        stdout.writeln(
          'PROBE $page vertical $pageVertical; in its case $pageRelative; '
          'horizontal $pageHorizontal; '
          '$pageMissing of ${chrome.length} with another number of rects',
        );
        vertical.addAll(pageVertical);
        relative.addAll(pageRelative);
        horizontal.addAll(pageHorizontal);
        missing += pageMissing;
      }
      if (vertical.total == 0) return;
      stdout.writeln(
        'PROBE all vertical $vertical; in its case $relative; '
        'horizontal $horizontal; $missing with another number of rects',
      );
    });
  });
}

/// The viewport headless Chrome gives a window of 800 by 600, which pages
/// written in vertical lines fill along its height.
const _viewportWidth = 800.0;
const _viewportHeight = 457.0;

/// The case [key] belongs to: the id that starts it.
String _caseOf(String key) =>
    RegExp(r'^[a-z]+\d+').firstMatch(key)?.group(0) ?? key;

/// Lays out the page at [path] at device [scale] with [reader] added, lets its pictures load
/// or fail as Chrome's virtual time does, and returns its answers.
Future<Map<String, Object?>> _measure(
  String path,
  String reader,
  double scale,
) async {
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
    extensions: allScriptExtensions,
    fonts: shotFontResolver(),
  );
  try {
    session.document.pump(_viewportWidth, _viewportHeight);
    session.reload(html);
    // The page reloaded is a new document.
    session.document.layout.deviceScale = scale;
    for (var round = 0; round < 20; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      session.runtime?.tick(Duration(milliseconds: round * 16));
      session.document.pump(_viewportWidth, _viewportHeight);
    }
    final runtime = session.runtime;
    if (runtime == null) return const {};
    runtime.runScript('window.__probeOut = window.__lineProbe();');
    final value = runtime.vm.globalObject.lookup('__probeOut');
    return (jsonDecode(runtime.vm.toStringValue(value)) as Map).cast();
  } finally {
    session.dispose();
  }
}
