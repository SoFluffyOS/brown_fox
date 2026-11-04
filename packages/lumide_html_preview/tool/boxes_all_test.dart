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
//
// BOXES_SITES may name several folders, comma-separated, and loose `.html`
// files in them count as pages too (the bench's synthetic pages).
// BOXES_TEXT=native shapes every paragraph natively instead of breaking plain
// text into lines in Dart, the reference the Dart answers must match;
// BOXES_VERIFY=1 checks every Dart answer against a native paragraph. Each
// page's `S` line counts paragraphs shaped natively by layout, answered in
// Dart, and the answers a native paragraph contradicted. BOXES_WIDTH and
// BOXES_HEIGHT set the first viewport (1280 by 900).
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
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
      final pages = <(String, File)>[];
      for (final root in sites.split(',')) {
        for (final entry in Directory(root).listSync()) {
          final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
          switch (entry) {
            case Directory():
              final index = File('${entry.path}/index.html');
              if (index.existsSync()) pages.add((name, index));
            case File() when name.endsWith('.html'):
              pages.add((name.substring(0, name.length - 5), entry));
          }
        }
      }
      pages.sort((a, b) => a.$1.compareTo(b.$1));
      final firstWidth = double.parse(env['BOXES_WIDTH'] ?? '1280');
      final height = double.parse(env['BOXES_HEIGHT'] ?? '900');
      final stats = StringBuffer();
      for (final (name, page) in pages) {
        if (only != null && !only.contains(name)) continue;
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: page.path,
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
        // Scripts read the viewport as they run, as they do in a tab that
        // is already shown at its size.
        session.document.pump(firstWidth, height);
        session.reload(page.readAsStringSync());
        final document = session.document;
        final mode = env['BOXES_LAYOUT'] ?? 'full';
        final engine = document.layout;
        engine.deferral.enabled = mode != 'whole';
        engine.plainLines
          ..enabled = env['BOXES_TEXT'] != 'native'
          ..verify = env['BOXES_VERIFY'] == '1'
          ..onMismatch = (what) => stdout.writeln('MISMATCH $name $what');
        final shapedBefore =
            engine.measuredParagraphs + engine.shapedParagraphs;
        final answeredBefore = engine.plainLines.answered;
        final styledBefore = engine.plainLines.answeredStyled;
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
                  bottom < document.layout.documentHeight + height) {
                document.pump(width, height, visibleBottom: bottom);
                bottom += 900;
              }
              document.pump(width, height);
            case 'reads':
              document.pump(width, height, visibleBottom: 900);
              for (var node = 0; node < document.arena.length; node += 37) {
                if (!document.arena.isElement(node)) continue;
                document.layoutFor(node);
                reads.add('R ${boxLine(node)}');
              }
              document.pump(width, height);
            default:
              document.pump(width, height);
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

        dump('initial', firstWidth);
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
        final shaped =
            engine.measuredParagraphs + engine.shapedParagraphs - shapedBefore;
        stats.writeln(
          'S $name shaped $shaped dart '
          '${engine.plainLines.answered - answeredBefore} '
          'styled ${engine.plainLines.answeredStyled - styledBefore} '
          'mismatches ${engine.plainLines.mismatches}',
        );
        session.dispose();
      }
      File('$outDir/stats.txt').writeAsStringSync(stats.toString());
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
