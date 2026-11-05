// The engine's side of tool/paint_probe.sh: draws each probe page at device
// scale 1 and 2, in the viewport Chrome's screenshots are taken at, and
// writes `<folder>__<case>@1x.png` and `@2x.png` for the script to compare.
//   PROBE_DIR    tool/paint_probe
//   PROBE_CASES  cases as folder/case, comma-separated
//   PROBE_OUT    folder to write the pictures into
//   PROBE_W, PROBE_H  viewport (default 400x300)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
import 'shot_fonts.dart';
import 'shot_settle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final dir = env['PROBE_DIR'];
  final out = env['PROBE_OUT'];
  testWidgets('paint against Chrome', (tester) async {
    if (dir == null || out == null) {
      markTestSkipped('PROBE_DIR and PROBE_OUT are not set');
      return;
    }
    final width = double.parse(env['PROBE_W'] ?? '400');
    final height = double.parse(env['PROBE_H'] ?? '300');
    Directory(out).createSync(recursive: true);
    await tester.runAsync(() async {
      for (final name in (env['PROBE_CASES'] ?? '').split(',')) {
        if (name.isEmpty) continue;
        final page = '$dir/$name.html';
        final file = name.replaceAll('/', '__');
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: page,
          extensions: allScriptExtensions,
          fonts: shotFontResolver(),
        );
        session.document.pump(width, height);
        session.reload(File(page).readAsStringSync());
        await settlePage(
          session,
          width,
          height,
          network: false,
          virtualCapMs: 2000,
          wallCapMs: 3000,
        );
        final document = session.document;
        // The selections and focus script made are drawn, as the view
        // draws them.
        final interaction = InteractionController(document)..connectScripts();
        session.attachInteraction(interaction);
        // Pictures load when first painted.
        final warm = ui.PictureRecorder();
        HtmlPainter(
          document,
        ).paint(ui.Canvas(warm), ui.Rect.fromLTWH(0, 0, width, height));
        warm.endRecording().dispose();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        document.pump(width, height);
        for (final scale in const [1, 2]) {
          document.layout.deviceScale = scale.toDouble();
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder)..scale(scale.toDouble());
          canvas.drawRect(
            ui.Rect.fromLTWH(0, 0, width, height),
            ui.Paint()..color = const ui.Color(0xFFFFFFFF),
          );
          HtmlPainter(
            document,
            showScrollbars: false,
          ).paint(canvas, ui.Rect.fromLTWH(0, 0, width, height));
          final image = await recorder.endRecording().toImage(
            (width * scale).round(),
            (height * scale).round(),
          );
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          if (data == null) continue;
          File(
            '$out/$file@${scale}x.png',
          ).writeAsBytesSync(Uint8List.sublistView(data));
        }
        stdout.writeln('PROBE drew $name');
        session.dispose();
      }
    });
  });
}
