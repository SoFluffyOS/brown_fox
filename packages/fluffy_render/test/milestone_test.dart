import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A page of [rows] list rows plus a button whose :active and :hover state
/// restyles one subtree, the way a click handler toggling a class would.
String _page(int rows) {
  final out = StringBuffer('<button id="go">go</button><ul>');
  for (var index = 0; index < rows; index++) {
    out.write(
      '<li class="row"><span class="name">item $index</span>'
      '<span class="meta">detail text for row $index</span></li>',
    );
  }
  out.write('</ul>');
  return out.toString();
}

const _css = '''
.row { padding: 4px 8px; border-bottom: 1px solid #ddd }
.row .meta { color: #666 }
#go { padding: 6px 12px; background: #eee }
#go:hover { background: #ccd }
#go:active { background: #99c }
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a click repaints in well under a frame on a 3000 node page', () {
    final doc = layoutHtml(_page(1000), css: _css, width: 800, height: 600);
    final interaction = InteractionController(doc);
    final button = doc.byId('go');
    final box = doc.layout.borderBoxInDocument(button);
    final x = box.left + 2;
    final y = box.top + 2;

    void frame() {
      doc.pump(800, 600);
      final recorder = ui.PictureRecorder();
      HtmlPainter(doc).paint(
        ui.Canvas(recorder),
        const ui.Rect.fromLTWH(0, 0, 800, 600),
      );
      recorder.endRecording().dispose();
    }

    interaction.pointerMove(x, y, 0);
    frame();
    for (var warm = 0; warm < 50; warm++) {
      interaction.pointerDown(x, y, 0);
      frame();
      interaction.pointerUp(x, y, 0);
      frame();
    }

    // Best of several rounds, so a busy machine does not fail it.
    const iterations = 200;
    var perFrameMs = double.infinity;
    for (var round = 0; round < 5; round++) {
      final watch = Stopwatch()..start();
      for (var index = 0; index < iterations; index++) {
        interaction.pointerDown(x, y, 0);
        frame();
        interaction.pointerUp(x, y, 0);
        frame();
      }
      watch.stop();
      // A click is a press and a release, each followed by one frame.
      final roundMs = watch.elapsedMicroseconds / iterations / 2 / 1000;
      if (roundMs < perFrameMs) perFrameMs = roundMs;
    }
    // ignore: avoid_print
    print(
      'click to repaint: ${perFrameMs.toStringAsFixed(3)} ms per frame '
      '(${doc.arena.length} nodes)',
    );
    // The budget in CONVENTIONS.md.
    expect(perFrameMs, lessThan(1));
  });

  test('a long page keeps at most 256 live paragraphs', () {
    final doc = layoutHtml(_page(1500), css: _css, width: 800, height: 600);
    for (var scroll = 0.0; scroll < 20000; scroll += 300) {
      final recorder = ui.PictureRecorder();
      HtmlPainter(doc).paint(
        ui.Canvas(recorder),
        ui.Rect.fromLTWH(0, scroll, 800, 600),
      );
      recorder.endRecording().dispose();
    }
    expect(doc.layout.paragraphs.length, lessThanOrEqualTo(256));
  });

  test(
    'a screen of more text than the pool holds is not shaped every frame',
    () async {
      final out = StringBuffer();
      for (var index = 0; index < 700; index++) {
        out.write('<p style="margin:0">line number $index</p>');
      }
      final doc = layoutHtml(out.toString(), width: 800, height: 8000);
      ui.Image? first;
      for (var frame = 0; frame < 3; frame++) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 800, 8000),
          ui.Paint()..color = const ui.Color(0xFFFFFFFF),
        );
        HtmlPainter(doc).paint(canvas, const ui.Rect.fromLTWH(0, 0, 800, 8000));
        final image = await recorder.endRecording().toImage(800, 8000);
        if (frame == 0) first = image;
        if (frame == 1) {
          // Everything is recorded by now; nothing may be evicted again.
          final evictions = doc.layout.paragraphs.evictions;
          final again = ui.PictureRecorder();
          HtmlPainter(doc).paint(
            ui.Canvas(again),
            const ui.Rect.fromLTWH(0, 0, 800, 8000),
          );
          again.endRecording().dispose();
          expect(doc.layout.paragraphs.evictions, evictions);
        }
        if (frame == 2) {
          final a = await first?.toByteData();
          final b = await image.toByteData();
          expect(a?.buffer.asUint8List(), b?.buffer.asUint8List());
        }
      }
      expect(doc.layout.paragraphs.length, lessThanOrEqualTo(256));
      expect(doc.layout.pictures.length, greaterThan(600));
    },
  );

  test(
    'a text edit on a 10,000 node page relays out well under 2 ms',
    () async {
      final doc = layoutHtml(_page(3400), css: _css, width: 800, height: 600);
      expect(doc.arena.length, greaterThan(10000));
      final target = doc.byId('go');
      expect(target, isNot(DocumentArena.noNode));
      // A row far down the page.
      var text = DocumentArena.noNode;
      for (var node = doc.arena.length ~/ 2; node < doc.arena.length; node++) {
        if (doc.arena.tagAtom[node] == Atoms.text) {
          text = node;
          break;
        }
      }
      final parent = doc.arena.parentIdx[text];
      var counter = 0;
      void edit() {
        doc.arena.textOverrides[text] = 'edited row text ${counter++}';
        doc.arena.markDirty(text, DirtyFlags.all);
        doc.arena.markDirty(parent, DirtyFlags.all);
        doc.pump(800, 600);
      }

      for (var warm = 0; warm < 50; warm++) {
        edit();
      }
      final laidOutBefore = doc.layout.blocksLaidOut;
      for (var run = 0; run < 20; run++) {
        edit();
      }
      final blocksPerEdit = (doc.layout.blocksLaidOut - laidOutBefore) ~/ 20;
      // The best of 20 edits, in up to four rounds a moment apart: a machine
      // loaded by other suites slowed every edit of a round at times (1.46
      // ms where most runs give 1.2), while an edit that lays out more of
      // the page is slow in every round, and counted above.
      var best = double.infinity;
      for (var round = 0; round < 4 && best >= 1.5; round++) {
        if (round > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        for (var run = 0; run < 20; run++) {
          final watch = Stopwatch()..start();
          edit();
          final ms = watch.elapsedMicroseconds / 1000;
          if (ms < best) best = ms;
        }
      }
      // ignore: avoid_print
      print(
        'text edit relayout: ${best.toStringAsFixed(3)} ms best of 20 '
        '(${doc.arena.length} nodes, $blocksPerEdit blocks per edit)',
      );
      expect(blocksPerEdit, lessThan(30));
      expect(best, lessThan(1.5));
    },
  );

  test('scrolling repaints without laying anything out again', () {
    final doc = layoutHtml(_page(3400), css: _css, width: 800, height: 600);
    final laidOut = doc.layout.blocksLaidOut;
    final runs = doc.layout.runsLaidOut;
    for (var scroll = 0.0; scroll < 30000; scroll += 450) {
      doc.pump(800, 600);
      final recorder = ui.PictureRecorder();
      HtmlPainter(doc).paint(
        ui.Canvas(recorder),
        ui.Rect.fromLTWH(0, scroll, 800, 600),
      );
      recorder.endRecording().dispose();
    }
    expect(doc.layout.blocksLaidOut, laidOut);
    expect(doc.layout.runsLaidOut, runs);
  });
}
