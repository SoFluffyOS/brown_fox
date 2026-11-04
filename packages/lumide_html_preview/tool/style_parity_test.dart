// Checks that matching rules once per chain of ancestors gives the same
// styles as matching every element on its own, on saved pages. PARITY_HTML
// holds page paths separated by `:`.
import 'dart:io';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pages = Platform.environment['PARITY_HTML'];
  testWidgets('style parity', (tester) async {
    if (pages == null) {
      markTestSkipped('PARITY_HTML is not set');
      return;
    }
    await tester.runAsync(() async {
      for (final path in pages.split(':')) {
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: path,
          extensions: allScriptExtensions,
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
        );
        session.reload(File(path).readAsStringSync());
        session.document.pump(1280, 900);
        final styles = session.document.styles;
        final arena = session.document.arena;
        styles.matchByChain = true;
        styles.resolveAll();
        final byChain = [
          for (var node = 0; node < arena.length; node++) arena.styleId[node],
        ];
        styles.matchByChain = Platform.environment['PARITY_SAME'] != null;
        styles.resolveAll();
        var differing = 0;
        for (var node = 0; node < arena.length; node++) {
          if (arena.styleId[node] == byChain[node]) continue;
          final was = styles.pool[byChain[node]];
          final now = styles.pool[arena.styleId[node]];
          final lanes = [
            for (var prop = 0; prop < Prop.count; prop++)
              if (was.kindOf(prop) != now.kindOf(prop) ||
                  was.numberOf(prop) != now.numberOf(prop) ||
                  was.pxOf(prop) != now.pxOf(prop))
                PropertyTable.infos[prop].name,
          ];
          // Equal lanes under different ids come from math expressions the
          // registry numbers afresh on every pass.
          if (lanes.isEmpty) continue;
          differing++;
          if (differing <= 5) {
            stdout.writeln(
              'PARITY $path node $node '
              '<${arena.atoms.resolve(arena.tagAtom[node])}> $lanes',
            );
          }
        }
        stdout.writeln(
          'PARITY $path nodes=${arena.length} differing=$differing',
        );
        session.dispose();
      }
    });
  });
}
