// Writes every element's box of a saved page, one line per element, so two
// builds of the engine can be compared with diff. BOXES_HTML is the page,
// BOXES_OUT the file to write, BOXES_W and BOXES_H the viewport.
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
import 'real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['BOXES_HTML'];
  final out = env['BOXES_OUT'];
  testWidgets('boxes', (tester) async {
    if (html == null || out == null) {
      markTestSkipped('BOXES_HTML and BOXES_OUT are not set');
      return;
    }
    await tester.runAsync(() async {
      final realFonts = env['PROFILE_FONTS'] == '1';
      if (realFonts) await loadRealFonts();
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
      session.reload(File(html).readAsStringSync());
      final document = session.document;
      document.pump(
        double.parse(env['BOXES_W'] ?? '1280'),
        double.parse(env['BOXES_H'] ?? '900'),
      );
      final arena = document.arena;
      final lines = StringBuffer();
      for (var node = 0; node < arena.length; node++) {
        if (!arena.isElement(node)) continue;
        final box = document.layout.borderBoxInDocument(node);
        final tag = arena.atoms.resolve(arena.tagAtom[node]);
        lines.writeln(
          '$node $tag ${box.left.toStringAsFixed(2)} '
          '${box.top.toStringAsFixed(2)} ${box.width.toStringAsFixed(2)} '
          '${box.height.toStringAsFixed(2)}',
        );
      }
      File(out).writeAsStringSync(lines.toString());
      session.dispose();
    });
  });
}
