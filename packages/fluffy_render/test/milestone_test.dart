import 'dart:ui' as ui;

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

    const iterations = 200;
    final watch = Stopwatch()..start();
    for (var index = 0; index < iterations; index++) {
      interaction.pointerDown(x, y, 0);
      frame();
      interaction.pointerUp(x, y, 0);
      frame();
    }
    watch.stop();
    // A click is a press and a release, each followed by one frame.
    final perFrameMs = watch.elapsedMicroseconds / iterations / 2 / 1000;
    // ignore: avoid_print
    print(
      'click to repaint: ${perFrameMs.toStringAsFixed(3)} ms per frame '
      '(${doc.arena.length} nodes)',
    );
    expect(perFrameMs, lessThan(2));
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
}
