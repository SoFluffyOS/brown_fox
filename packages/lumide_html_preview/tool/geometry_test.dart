// Writes the border boxes of a saved page's rendered elements as the engine
// lays them out, read by tool/geometry/collect.js once the page has settled
// as tool/shot_test.dart settles it. Run through tool/geometry.sh, which sets
// the variables:
//   GEO_HTML  path of the page       GEO_OUT  JSON file to write
//   GEO_W     viewport width         GEO_H    viewport height
//   GEO_FONT_DELAY_MS  how long a font file on disk takes to arrive
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
import 'shot_fonts.dart';
import 'shot_settle.dart';

const _marker = 'GEOMETRY ';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['GEO_HTML'];
  final out = env['GEO_OUT'];
  testWidgets('geometry of the page', (tester) async {
    if (html == null || out == null) {
      markTestSkipped('GEO_HTML and GEO_OUT are not set');
      return;
    }
    final width = double.parse(env['GEO_W'] ?? '1280');
    final height = double.parse(env['GEO_H'] ?? '800');
    final collect = File(
      '${Directory.current.path}/tool/geometry/collect.js',
    ).readAsStringSync();
    await tester.runAsync(() async {
      final host = RecordingPreviewHost();
      final clock = PageClock();
      final session = PreviewSession(
        scriptClock: clock.read,
        sources: FileSystemSources(),
        host: host,
        entryPath: html,
        extensions: allScriptExtensions,
        fonts: shotFontResolver(),
        fontLatency: switch (int.parse(env['GEO_FONT_DELAY_MS'] ?? '0')) {
          0 => null,
          final ms => (_) => Future<void>.delayed(Duration(milliseconds: ms)),
        },
      );
      session.document.pump(width, height);
      session.reload(File(html).readAsStringSync());
      await settlePage(
        session,
        width,
        height,
        network: false,
        virtualCapMs: settleClockMs,
        clock: clock,
        wallCapMs: 5000,
      );
      // As the screenshot does: pictures only styles name start loading when
      // first painted, and decoded ones get time to change the layout.
      final warm = ui.PictureRecorder();
      HtmlPainter(
        session.document,
      ).paint(ui.Canvas(warm), ui.Rect.fromLTWH(0, 0, width, height));
      warm.endRecording().dispose();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      session.document.pump(width, height);
      final before = host.consoleLines.length;
      session.runtime?.runScript(
        "console.log('$_marker' + $collect)",
        name: 'geometry',
      );
      final lines = host.consoleLines.skip(before);
      final answer = lines.where((line) => line.startsWith(_marker));
      if (answer.isEmpty) {
        stdout.writeln('GEO no answer: ${lines.join(' | ')}');
      } else {
        File(out).writeAsStringSync(answer.first.substring(_marker.length));
        stdout.writeln('GEO wrote $out');
      }
      session.dispose();
    });
  });
}
