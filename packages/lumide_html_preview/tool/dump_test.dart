// Prints the layout boxes of a saved page, for finding where a layout goes
// wrong. DUMP_HTML is the page, DUMP_DEPTH how deep to print (default 6),
// DUMP_FROM an element id or class to start from.
import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['DUMP_HTML'];
  testWidgets('dump layout', (tester) async {
    if (html == null) {
      markTestSkipped('DUMP_HTML is not set');
      return;
    }
    await tester.runAsync(() async {
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: html,
        extensions: allScriptExtensions,
      );
      session.reload(File(html).readAsStringSync());
      final document = session.document;
      document.pump(1280, 900);
      final arena = document.arena;
      final maxDepth = int.parse(env['DUMP_DEPTH'] ?? '6');
      final from = env['DUMP_FROM'];
      var start = 0;
      if (from != null) {
        for (var node = 0; node < arena.length; node++) {
          if (!arena.isElement(node)) continue;
          final id = arena.attribute(node, Atoms.idAttr) ?? '';
          final classes = arena.attribute(node, Atoms.classAttr) ?? '';
          if (id == from || classes.split(' ').contains(from)) {
            start = node;
            break;
          }
        }
      }
      void walk(int node, int depth) {
        if (depth > maxDepth) return;
        if (!arena.isElement(node)) return;
        final tag = arena.atoms.resolve(arena.tagAtom[node]);
        final id = arena.attribute(node, Atoms.idAttr);
        final classes = arena.attribute(node, Atoms.classAttr);
        final style = document.styles.styleOf(node);
        final box = document.layout.borderBoxInDocument(node);
        stdout.writeln(
          '${'  ' * depth}$tag${id != null ? '#$id' : ''}'
          '${classes != null ? '.${classes.replaceAll(' ', '.')}' : ''} '
          '[${box.left.round()},${box.top.round()} ${box.width.round()}x${box.height.round()}] '
          'display=${Kw.nameOf(style.display)}',
        );
        var child = arena.firstChildIdx[node];
        while (child != DocumentArena.noNode) {
          walk(child, depth + 1);
          child = arena.nextSiblingIdx[child];
        }
      }

      walk(start, 0);
      session.dispose();
    });
  });
}
