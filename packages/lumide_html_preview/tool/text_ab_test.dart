// Times a full layout of freshly loaded pages, alternating text in several
// fonts broken into lines in Dart with only text in one font, so the two
// share the machine's noise. TEXT_AB_PAGES lists the pages (comma-separated
// index.html paths), TEXT_AB_RUNS the layouts of each kind, twice over (12).
// Real fonts.
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
import 'real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final pages = env['TEXT_AB_PAGES'];
  testWidgets('layout with and without text in several fonts in Dart', (
    tester,
  ) async {
    if (pages == null) {
      markTestSkipped('TEXT_AB_PAGES is not set');
      return;
    }
    final runs = int.tryParse(env['TEXT_AB_RUNS'] ?? '') ?? 12;
    await tester.runAsync(() async {
      await loadRealFonts();
      for (final path in pages.split(',')) {
        final page = File(path);
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: page.path,
          extensions: allScriptExtensions,
          fonts: FontResolver(),
        );
        session.document.pump(1280, 800);
        final html = page.readAsStringSync();
        final styled = <double>[];
        final plain = <double>[];
        for (var index = 0; index < runs * 4; index++) {
          // A, B, B, A: whichever goes first after a reload pays for the
          // one before, so each kind goes first as often.
          final withStyled = index % 4 == 0 || index % 4 == 3;
          session.reload(html);
          final document = session.document;
          document.layout.plainLines.styledEnabled = withStyled;
          final clock = Stopwatch()..start();
          document.pump(1280, 800);
          final ms = clock.elapsedMicroseconds / 1000;
          switch (withStyled) {
            case true:
              styled.add(ms);
            case false:
              plain.add(ms);
          }
        }
        double median(List<double> values) =>
            (List.of(values)..sort())[values.length ~/ 2];
        stdout.writeln(
          'AB $path several fonts ${median(styled).toStringAsFixed(1)} ms, '
          'one font ${median(plain).toStringAsFixed(1)} ms',
        );
        session.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
