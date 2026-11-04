// Times the phases of loading a saved page: parse, styles, layout, paint.
// PROFILE_HTML is the page, PROFILE_W and PROFILE_H the viewport.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';
import 'real_fonts.dart';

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
      final realFonts = env['PROFILE_FONTS'] == '1';
      if (realFonts) await loadRealFonts();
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
      _warmPhases(document, width, height);
      session.dispose();
    });
  });
}

double _best(int runs, void Function() body) {
  var best = double.infinity;
  for (var run = 0; run < runs; run++) {
    final watch = Stopwatch()..start();
    body();
    final ms = watch.elapsedMicroseconds / 1000;
    if (ms < best) best = ms;
  }
  return best;
}

int _lastBoxes = 0;

/// One painter per document, as the viewport keeps, so what it caches
/// between frames shows in the numbers.
final Expando<HtmlPainter> _painters = Expando('painters');

void _paint(FluffyDocument document, double width, double top, double height) {
  final recorder = ui.PictureRecorder();
  final painter = _painters[document] ??= HtmlPainter(document);
  painter.paint(
    ui.Canvas(recorder),
    ui.Rect.fromLTWH(0, top, width, height),
  );
  _lastBoxes = painter.boxesPainted;
  recorder.endRecording().dispose();
}

/// Warmed numbers: relayout, scroll frames and one-node edits.
void _warmPhases(FluffyDocument document, double width, double height) {
  final arena = document.arena;
  document.styles.stats.reset();
  document.styles.resolveAll();
  final cascade = document.styles.stats;
  stdout.writeln(
    'CASCADE styled=${cascade.nodesStyled} candidates=${cascade.candidates} '
    'ancestorChecked=${cascade.ancestorChecked} bloomRejected=${cascade.bloomRejected} '
    'fullMatches=${cascade.fullMatches} matched=${cascade.matched} '
    'shares=${cascade.styleShares} pool=${document.styles.pool.length} '
    'rules=${document.styles.ruleCount}',
  );
  final index = document.styles.indexShape();
  stdout.writeln('INDEX $index');
  final fullStyle = _best(5, document.styles.resolveAll);
  final blocksBefore = document.layout.blocksLaidOut;
  final runsBefore = document.layout.runsLaidOut;
  final measuredBefore = document.layout.measuredParagraphs;
  final fullLayout = _best(5, () {
    document.layout.store.invalidateAll();
    document.layout.layoutDocument(width, height);
  });
  final blocksPerLayout = (document.layout.blocksLaidOut - blocksBefore) / 5;
  final runsPerLayout = (document.layout.runsLaidOut - runsBefore) / 5;
  final measuredPerLayout =
      (document.layout.measuredParagraphs - measuredBefore) / 5;
  final docHeight = document.layout.documentHeight;
  final firstPaint = _best(5, () => _paint(document, width, 0, height));
  // A page whose root clips (html and body at 100% height) scrolls inside a
  // box, so find the element with the most to scroll.
  var scroller = DocumentArena.noNode;
  var reach = 0.0;
  final engine = document.layout;
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    if (!engine.style(node).clipsContent) continue;
    final range = engine.maxScroll(node).dy;
    if (range > reach) {
      reach = range;
      scroller = node;
    }
  }
  final scrollRange = switch (docHeight > height * 2) {
    true => docHeight - height,
    false => reach,
  };
  var scrollWorst = 0.0;
  final evictionsBefore = engine.paragraphs.evictions;
  var scrollTotal = 0.0;
  var frames = 0;
  if (scrollRange > height) {
    final step = scrollRange / 40;
    for (var pass = 0; pass < 2; pass++) {
      for (var top = 0.0; top < scrollRange; top += step) {
        final watch = Stopwatch()..start();
        switch (docHeight > height * 2) {
          case true:
            _paint(document, width, top, height);
          case false:
            engine.setScroll(scroller, 0, top);
            _paint(document, width, 0, height);
        }
        final ms = watch.elapsedMicroseconds / 1000;
        if (pass == 1) {
          scrollTotal += ms;
          frames++;
          if (ms > scrollWorst) scrollWorst = ms;
        }
      }
    }
    if (scroller != DocumentArena.noNode) engine.setScroll(scroller, 0, 0);
  }
  // One text edit in the middle of the document, then pump and paint.
  var textNode = DocumentArena.noNode;
  var elementNode = DocumentArena.noNode;
  bool visibleText(int node) {
    if (arena.tagAtom[node] != Atoms.text) return false;
    if (arena.textOf(node).trim().length < 8) return false;
    final parent = arena.parentIdx[node];
    final tag = arena.tagAtom[parent];
    return tag != Atoms.script && tag != Atoms.style && tag != Atoms.title;
  }

  for (var node = arena.length ~/ 3; node < arena.length; node++) {
    if (textNode == DocumentArena.noNode && visibleText(node)) {
      textNode = node;
    }
    if (elementNode == DocumentArena.noNode &&
        arena.isElement(node) &&
        engine.width(node) > 0 &&
        arena.tagAtom[node] != Atoms.script &&
        arena.tagAtom[node] != Atoms.style) {
      elementNode = node;
    }
    if (textNode != DocumentArena.noNode &&
        elementNode != DocumentArena.noNode) {
      break;
    }
  }
  stdout.writeln(
    'DBG nodes=${arena.length} text=$textNode el=$elementNode '
    'parentTag=${arena.atoms.resolve(arena.tagAtom[arena.parentIdx[textNode]])} '
    'parentSubtree=${arena.subtreeSize[arena.parentIdx[textNode]]} '
    'siblingsAfterParent=${_after(arena, arena.parentIdx[textNode])}',
  );
  var edit = 0;
  // The first pump after the layout above also settles the viewport.
  document.pump(width, height);
  final styledBefore = document.styles.stats.nodesStyled;
  final textEdit = _best(10, () {
    if (textNode == DocumentArena.noNode) return;
    arena.textOverrides[textNode] = 'edited text number ${edit++}';
    arena.markDirty(textNode, DirtyFlags.all);
    arena.markDirty(arena.parentIdx[textNode], DirtyFlags.all);
    document.pump(width, height);
    _paint(document, width, 0, height);
  });
  final styledPerEdit = (document.styles.stats.nodesStyled - styledBefore) / 10;
  final classAtom = arena.atoms.intern('class');
  final classEdit = _best(10, () {
    if (elementNode == DocumentArena.noNode) return;
    arena.setAttribute(elementNode, classAtom, 'edited-${edit++}');
    document.pump(width, height);
    _paint(document, width, 0, height);
  });
  stdout.writeln(
    'WARM fullStyle=${fullStyle.toStringAsFixed(1)}ms fullLayout=${fullLayout.toStringAsFixed(1)}ms '
    'blocks=${blocksPerLayout.round()} runs=${runsPerLayout.round()} measured=${measuredPerLayout.round()} reused=${document.layout.measured.reused} scriptHits=${document.layout.scripts.hits} '
    'paint=${firstPaint.toStringAsFixed(2)}ms boxes=$_lastBoxes '
    'evictions/scrollFrame=${((engine.paragraphs.evictions - evictionsBefore) / (frames == 0 ? 1 : frames * 2)).toStringAsFixed(1)} '
    'scrollAvg=${(scrollTotal / (frames == 0 ? 1 : frames)).toStringAsFixed(2)}ms '
    'scrollWorst=${scrollWorst.toStringAsFixed(2)}ms '
    'textEdit=${textEdit.toStringAsFixed(2)}ms '
    'classEdit=${classEdit.toStringAsFixed(2)}ms '
    'styledPerTextEdit=${styledPerEdit.toStringAsFixed(0)} '
    'shadow=${!arena.shadow.isEmpty} '
    'arenaCap=${arena.capacity} paragraphs=${document.layout.paragraphs.length} '
    'rss=${(ProcessInfo.currentRss / 1048576).toStringAsFixed(0)}MB',
  );
}

int _after(DocumentArena arena, int node) {
  var count = 0;
  var cursor = arena.nextSiblingIdx[node];
  while (cursor != DocumentArena.noNode) {
    count++;
    cursor = arena.nextSiblingIdx[cursor];
  }
  return count;
}
