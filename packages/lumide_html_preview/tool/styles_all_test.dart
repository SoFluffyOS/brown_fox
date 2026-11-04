// Writes a hash of every element's computed style, and of its generated
// boxes, for each saved site under DUMP_SITES (a folder of folders with an
// index.html) into DUMP_OUT, in tree order: after load, after a sheet a
// script adds, after a class toggle on the body and back, after class,
// id, style, data- and aria- edits, and after a full restyle. Two builds of
// the engine are compared with diff; within one dump, `attributes` and
// `full` must agree, which checks invalidation. Styles are read through
// StyleEngine.styleOf, so elements left to be styled on demand are styled
// as a read would. DUMP_ONLY names sites, DUMP_TWICE=1 loads each page
// twice so the second takes its sheets from the cache.
import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  testWidgets('style dump', (tester) async {
    final sites = env['DUMP_SITES'];
    final out = env['DUMP_OUT'];
    if (sites == null || out == null) return;
    await tester.runAsync(() async {
      Directory(out).createSync(recursive: true);
      final only = (env['DUMP_ONLY'] ?? '')
          .split(',')
          .where((s) => s.isNotEmpty)
          .toList();
      final folders =
          Directory(sites).listSync().whereType<Directory>().toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final folder in folders) {
        final name = folder.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (only.isNotEmpty && !only.contains(name)) continue;
        final page = File('${folder.path}/index.html');
        if (!page.existsSync()) continue;
        final session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: page.path,
          extensions: allScriptExtensions,
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
        );
        session.reload(page.readAsStringSync());
        // Loaded again, a page takes its sheets from the cache.
        if (env['DUMP_TWICE'] == '1') session.reload(page.readAsStringSync());
        final document = session.document;
        document.pump(1280, 900);
        final styles = document.styles;
        final arena = document.arena;
        final buffer = StringBuffer();
        void dump(String label) {
          styles.resolveDirty();
          buffer.writeln('== $label');
          final order = <int>[];
          void walk(int node) {
            if (arena.isElement(node) && !arena.isPseudo(node)) order.add(node);
            var child = arena.firstChildIdx[node];
            while (child != DocumentArena.noNode) {
              walk(child);
              child = arena.nextSiblingIdx[child];
            }
          }

          walk(0);
          for (final node in order) {
            if (arena.parentIdx[node] == DocumentArena.noNode &&
                arena.tagAtom[node] != Atoms.html) {
              continue;
            }
            final style = styles.styleOf(node);
            final lanes = StringBuffer();
            for (var prop = 0; prop < Prop.count; prop++) {
              final second = style.pxOf(prop);
              if (second == MathRegistry.marker) {
                lanes.write('${style.kindOf(prop)}:M;');
                continue;
              }
              final kind = style.kindOf(prop);
              final first = style.numberOf(prop);
              final shown = switch (kind == ValueKind.atom) {
                true => arena.atoms.resolve(first.toInt()),
                false => '$first',
              };
              lanes.write('$kind:$shown:$second;');
            }
            for (final before in const [true, false]) {
              final box = arena.pseudoOf(node, before: before);
              if (box == DocumentArena.noNode) continue;
              final pseudo = styles.styleOf(box);
              lanes.write('|$before');
              for (var prop = 0; prop < Prop.count; prop++) {
                final value = switch (pseudo.kindOf(prop) == ValueKind.atom) {
                  true => arena.atoms.resolve(pseudo.numberOf(prop).toInt()),
                  false => '${pseudo.numberOf(prop)}',
                };
                lanes.write('${pseudo.kindOf(prop)}:$value;');
              }
              lanes.write(arena.textContent(box));
            }
            buffer.writeln(
              '${arena.atoms.resolve(arena.tagAtom[node])} ${arena.attribute(node, Atoms.idAttr) ?? ''} ${lanes.toString().hashCode}',
            );
          }
        }

        dump('load');
        final body = [
          for (var node = 0; node < arena.length; node++)
            if (arena.tagAtom[node] == Atoms.body) node,
        ];
        session.runtime?.runScript(
          'var __s=document.createElement("style");'
          '__s.textContent=".bench-toggle p,.bench-toggle li,.bench-toggle div,'
          '.bench-toggle span{padding-left:1px}.bench-toggle a{color:#c00}";'
          '(document.head||document.documentElement).appendChild(__s);',
          name: 'setup',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        document.pump(1280, 900);
        dump('sheet');
        if (body.isNotEmpty) {
          final node = body.first;
          final old = arena.attribute(node, Atoms.classAttr) ?? '';
          arena.setAttribute(node, Atoms.classAttr, '$old bench-toggle');
          dump('toggle');
          arena.setAttribute(node, Atoms.classAttr, old);
          dump('untoggle');
        }
        final tree = <int>[];
        void collect(int node) {
          if (arena.isElement(node) && !arena.isPseudo(node)) tree.add(node);
          var child = arena.firstChildIdx[node];
          while (child != DocumentArena.noNode) {
            collect(child);
            child = arena.nextSiblingIdx[child];
          }
        }

        collect(0);
        // Class edits on every 53rd element: drop its first class, then
        // give it the classes of the element 101 later.
        var edits = 0;
        for (var at = 0; at < tree.length; at += 53) {
          final node = tree[at];
          if (arena.tagAtom[node] == Atoms.html) continue;
          final other = tree[(at + 101) % tree.length];
          final classes = (arena.attribute(other, Atoms.classAttr) ?? '');
          arena.setAttribute(node, Atoms.classAttr, classes);
          edits++;
        }
        dump('edits $edits');
        final dataAtom = arena.atoms.intern('data-state');
        final ariaAtom = arena.atoms.intern('aria-expanded');
        for (var at = 1; at < tree.length; at++) {
          final node = tree[at];
          if (arena.tagAtom[node] == Atoms.html) continue;
          if (at % 37 == 0) arena.setAttribute(node, dataAtom, 'open');
          if (at % 41 == 0) arena.setAttribute(node, ariaAtom, 'true');
          if (at % 59 == 0) arena.setAttribute(node, Atoms.idAttr, 'zz$at');
          if (at % 67 == 0) {
            arena.setAttribute(
              node,
              Atoms.style,
              'color: red; padding-left: 3px',
            );
          }
          if (at % 71 == 0) arena.removeAttribute(node, Atoms.classAttr);
        }
        dump('attributes');
        final quirks = styles.quirksMode;
        styles.quirksMode = !quirks;
        styles.quirksMode = quirks;
        styles.resolveAll();
        dump('full');
        File('$out/$name.txt').writeAsStringSync(buffer.toString());
        stdout.writeln('DUMP $name ${arena.length}');
        session.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
