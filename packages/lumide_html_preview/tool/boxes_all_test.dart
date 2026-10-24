// Writes the boxes of every saved site under BOXES_SITES (a folder of folders
// with an index.html) into BOXES_OUTDIR, once at the viewport size, once after
// a resize and once after a class toggle on the body, so two builds of the
// engine can be compared with diff across a whole corpus. PROFILE_FONTS=1
// shapes real fonts. BOXES_LAYOUT picks how layout gets there: `full` (the
// default) in one pass, `scroll` viewport first and then a screen at a time
// down to the end, `reads` viewport first and then a geometry read of every
// 37th element, `whole` with viewport-first layout turned off. All four must
// give the same boxes. The `R` lines hold what each of those reads returned
// at the time of the read (the boxes of the finished layout in the other
// modes), so a read that claimed an exact box too early shows up too.
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final sites = env['BOXES_SITES'];
  final outDir = env['BOXES_OUTDIR'];
  testWidgets('boxes of a corpus', (tester) async {
    if (sites == null || outDir == null) {
      markTestSkipped('BOXES_SITES and BOXES_OUTDIR are not set');
      return;
    }
    await tester.runAsync(() async {
      final realFonts = env['PROFILE_FONTS'] == '1';
      if (realFonts) await loadRealFonts();
      Directory(outDir).createSync(recursive: true);
      final onlyList = env['BOXES_ONLY'] ?? '';
      final only = switch (onlyList.isEmpty) {
        true => null,
        false => onlyList.split(','),
      };
      final folders =
          Directory(sites).listSync().whereType<Directory>().toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final folder in folders) {
        final name = folder.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (only != null && !only.contains(name)) continue;
        final page = File('${folder.path}/index.html');
        if (!page.existsSync()) continue;
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: page.path,
          fonts: switch (realFonts) {
            true => FontResolver(),
            false => FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
          },
        );
        session.reload(page.readAsStringSync());
        final document = session.document;
        final mode = env['BOXES_LAYOUT'] ?? 'full';
        document.layout.deferral.enabled = mode != 'whole';
        final reads = <String>[];
        String boxLine(int node) {
          final box = document.layout.borderBoxInDocument(node);
          final tag = document.arena.atoms.resolve(
            document.arena.tagAtom[node],
          );
          return '$node $tag ${box.left.toStringAsFixed(2)} '
              '${box.top.toStringAsFixed(2)} ${box.width.toStringAsFixed(2)} '
              '${box.height.toStringAsFixed(2)}';
        }

        void settle(double width) {
          reads.clear();
          switch (mode) {
            case 'scroll':
              // Down to the end of the page; boxes that scroll a view of
              // their own still hold estimates there, which the last pump
              // lays out.
              var bottom = 900.0;
              while (!document.layout.deferral.isComplete &&
                  bottom < document.layout.documentHeight + 900) {
                document.pump(width, 900, visibleBottom: bottom);
                bottom += 900;
              }
              document.pump(width, 900);
            case 'reads':
              document.pump(width, 900, visibleBottom: 900);
              for (var node = 0; node < document.arena.length; node += 37) {
                if (!document.arena.isElement(node)) continue;
                document.layoutFor(node);
                reads.add('R ${boxLine(node)}');
              }
              document.pump(width, 900);
            default:
              document.pump(width, 900);
          }
          if (mode == 'reads') return;
          for (var node = 0; node < document.arena.length; node += 37) {
            if (document.arena.isElement(node)) reads.add('R ${boxLine(node)}');
          }
        }

        final lines = StringBuffer();
        void dump(String label, double width) {
          settle(width);
          lines.writeln('## $label ${document.layout.documentHeight}');
          final arena = document.arena;
          for (var node = 0; node < arena.length; node++) {
            if (arena.isElement(node)) lines.writeln(boxLine(node));
          }
          reads.forEach(lines.writeln);
        }

        dump('initial', 1280);
        dump('resized', 1043);
        session.runtime?.runScript(
          'var s=document.createElement("style");s.textContent='
          '".zz p,.zz li,.zz div,.zz span{padding-left:3px}.zz a{color:#c00}";'
          'document.head.appendChild(s);document.body.classList.add("zz");',
          name: 'toggle',
        );
        await Future<void>.delayed(const Duration(milliseconds: 5));
        dump('toggled', 1043);
        File('$outDir/$name').writeAsStringSync(lines.toString());
        session.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
