// Times the phases of loading a saved page: parse, styles, layout, paint.
// PROFILE_HTML is the page, PROFILE_W and PROFILE_H the viewport.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['PROFILE_HTML'];
  testWidgets('profile', (tester) async {
    if (html == null) {
      markTestSkipped('PROFILE_HTML is not set');
      return;
    }
    await tester.runAsync(() async {
      final width = double.parse(env['PROFILE_W'] ?? '1280');
      final height = double.parse(env['PROFILE_H'] ?? '900');
      final source = File(html).readAsStringSync();
      final rssBefore = ProcessInfo.currentRss;
      final watch = Stopwatch()..start();
      final scratch = DocumentArena(AtomTable());
      HtmlParser(scratch).parse(StringSourceText(source));
      final parseMs = watch.elapsedMilliseconds;
      watch
        ..reset()
        ..start();
      final plain = FluffyDocument(fonts: FontResolver());
      plain.loadString(source);
      final sheetsMs = watch.elapsedMilliseconds;
      watch
        ..reset()
        ..start();
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: html,
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      session.reload(source);
      final loadMs = watch.elapsedMilliseconds;
      final document = session.document;
      watch
        ..reset()
        ..start();
      document.pump(width, height);
      final layoutMs = watch.elapsedMilliseconds;
      watch
        ..reset()
        ..start();
      document.styles.stats.reset();
      final recorder = ui.PictureRecorder();
      HtmlPainter(document).paint(
        ui.Canvas(recorder),
        ui.Rect.fromLTWH(0, 0, width, height),
      );
      recorder.endRecording().dispose();
      final paintMs = watch.elapsedMilliseconds;
      // A second layout after a resize shows the incremental cost.
      watch
        ..reset()
        ..start();
      document.pump(width - 37, height);
      final resizeMs = watch.elapsedMilliseconds;
      watch
        ..reset()
        ..start();
      document.pump(width - 37, height);
      final idleMs = watch.elapsedMicroseconds / 1000;
      stdout.writeln(
        'PROFILE nodes=${document.arena.length} parseOnly=${parseMs}ms '
        'parse+sheets+styles=${sheetsMs}ms load(all+scripts)=${loadMs}ms '
        'layout=${layoutMs}ms paint=${paintMs}ms resizeLayout=${resizeMs}ms '
        'idlePump=${idleMs.toStringAsFixed(2)}ms '
        'docHeight=${document.layout.documentHeight.round()} '
        'paragraphs=${document.layout.paragraphs.length} '
        'rssGrowth=${((ProcessInfo.currentRss - rssBefore) / 1048576).toStringAsFixed(0)}MB',
      );
      session.dispose();
    });
  });
}
