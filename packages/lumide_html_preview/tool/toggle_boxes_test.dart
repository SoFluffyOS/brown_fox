// Checks that layout after the benchmark's class toggles is what a fresh
// layout of the same document gives: every saved site under BOXES_SITES (a
// folder of folders with an index.html, or loose `.html` files; several
// folders comma-separated) gets the bench's setup, five markup edits and
// TOGGLE_ROUNDS class toggles (6 by default), and after each one the border
// box of every element and the geometry of every line run is compared with
// what laying the page out again from nothing gives. Element boxes must be
// bit for bit the same; run numbers within 1e-4, as the same paragraph
// answered by a native paragraph or in Dart differs in the last bits.
// PROFILE_FONTS=1 shapes real fonts, as the bench does; BOXES_ONLY names
// some sites. Prints a `TOGGLE` line per site and fails when any box
// differs.
import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
import 'real_fonts.dart';

const _setup =
    'var __s=document.createElement("style");'
    '__s.textContent=".bench-toggle p,.bench-toggle li,.bench-toggle div,'
    '.bench-toggle span{padding-left:1px}.bench-toggle a{color:#c00}";'
    '(document.head||document.documentElement).appendChild(__s);'
    'var __d=document.createElement("div");__d.id="__bench_host";'
    'document.body.appendChild(__d);';

const _edit =
    'var __h=document.getElementById("__bench_host");var __m="";'
    'for(var __i=0;__i<200;__i++)__m+="<p class=\\"b"+(__i%5)+"\\">row "+__i+'
    '" <b>bold</b> <a href=\\"#\\">link</a></p>";__h.innerHTML=__m;';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final sites = env['BOXES_SITES'];
  testWidgets('toggled layout equals a fresh one', (tester) async {
    if (sites == null) {
      markTestSkipped('BOXES_SITES is not set');
      return;
    }
    await tester.runAsync(() async {
      final realFonts = env['PROFILE_FONTS'] == '1';
      if (realFonts) await loadRealFonts();
      final rounds = int.parse(env['TOGGLE_ROUNDS'] ?? '6');
      final only = env['BOXES_ONLY']?.split(',');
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
      const width = 1280.0;
      const height = 800.0;
      var failed = 0;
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
        session.document.pump(width, height);
        session.reload(page.readAsStringSync());
        final document = session.document..pump(width, height);
        final engine = document.layout;
        session.runtime?.runScript(_setup, name: 'setup');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        document.pump(width, height);
        for (var edit = 0; edit < 5; edit++) {
          session.runtime?.runScript(_edit, name: 'edit');
          document.pump(width, height);
        }
        final reusedBefore = engine.inline.runsReused;
        var differing = 0;
        String? first;
        for (var round = 0; round < rounds; round++) {
          session.runtime?.runScript(
            'document.body.classList.toggle("bench-toggle");',
            name: 'toggle',
          );
          document.pump(width, height);
          final toggled = _dump(document);
          // The fresh layout starts with nothing shaped remembered, as a page
          // just opened.
          engine.scripts.clear();
          engine.store.invalidateAll();
          document.arena.markDirty(
            engine.rootElement(),
            DirtyFlags.layout,
          );
          document.pump(width, height);
          final fresh = _dump(document);
          for (var line = 0; line < fresh.length; line++) {
            final kept = switch (line < toggled.length) {
              true => toggled[line],
              false => '<none>',
            };
            if (kept == fresh[line] || _near(kept, fresh[line])) continue;
            differing++;
            first ??= 'round $round: toggled "$kept" fresh "${fresh[line]}"';
          }
          if (toggled.length != fresh.length) differing++;
        }
        final kept = engine.inline.runsReused - reusedBefore;
        stdout.writeln(
          'TOGGLE $name nodes=${document.arena.length} kept=$kept '
          'differing=$differing${switch (first) {
            null => '',
            final text => ' first: $text',
          }}',
        );
        if (differing > 0) failed++;
        session.dispose();
      }
      stdout.writeln('TOGGLE sites failing: $failed');
      expect(failed, 0);
    });
  }, timeout: const Timeout(Duration(minutes: 60)));
}

/// The border box of every element and the geometry of every line run, one
/// line each, in document order.
List<String> _dump(FluffyDocument document) {
  final arena = document.arena;
  final layout = document.layout;
  final lines = <String>['height ${layout.documentHeight}'];
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    final box = layout.borderBoxInDocument(node);
    lines.add(
      '$node ${box.left} ${box.top} ${box.width} ${box.height}',
    );
    final runs = layout.store.runs[node];
    if (runs == null) continue;
    for (final run in runs) {
      lines.add(
        '  run ${run.items.first} ${run.x} ${run.y} ${run.width} '
        '${run.layoutWidth} ${run.height} ${run.baseline} '
        '${run.atomicOffsets}',
      );
    }
  }
  return lines;
}

/// Whether two run lines hold the same numbers to within 1e-4.
bool _near(String left, String right) {
  if (!left.startsWith('  run') || !right.startsWith('  run')) return false;
  final a = left.split(' ');
  final b = right.split(' ');
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] == b[index]) continue;
    final x = double.tryParse(a[index]);
    final y = double.tryParse(b[index]);
    if (x == null || y == null || (x - y).abs() > 1e-4) return false;
  }
  return true;
}
