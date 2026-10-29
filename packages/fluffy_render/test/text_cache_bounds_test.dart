import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The caches that hold native text, whatever a page feeds them: a page of
/// text far longer than they are is laid out and painted with the pool and
/// the pictures at their bounds.
void main() {
  ui.Paragraph paragraph() {
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle())..addText('x');
    return builder.build()..layout(const ui.ParagraphConstraints(width: 50));
  }

  ui.Picture picture() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const ui.Rect.fromLTWH(0, 0, 100, 100),
      ui.Paint(),
    );
    return recorder.endRecording();
  }

  group('paragraph pool', () {
    test('holds at most its capacity however many it is given', () {
      final pool = ParagraphPool();
      for (var key = 0; key < 3000; key++) {
        pool.put(key, paragraph());
        expect(pool.length, lessThanOrEqualTo(256));
      }
      expect(pool.evictions, 3000 - 256);
      pool.clear();
      expect(pool.length, 0);
    });

    test('holds at most its capacity when every paragraph is pinned', () {
      final pool = ParagraphPool(capacity: 16);
      for (var key = 0; key < 100; key++) {
        pool.put(key, paragraph(), pinned: true);
        expect(pool.length, lessThanOrEqualTo(16));
      }
      pool.clear();
    });
  });

  group('text picture cache', () {
    test('holds at most its pictures and its bytes', () {
      final cache = TextPictureCache(capacity: 64, maxBytes: 1 << 20);
      for (var key = 0; key < 1000; key++) {
        cache.put(key, picture());
        expect(cache.length, lessThanOrEqualTo(64));
        expect(cache.bytes, lessThanOrEqualTo(1 << 20));
      }
    });
  });

  test('a page of ten thousand paragraphs keeps its pool at the bound', () {
    final rows = [
      for (var row = 0; row < 10000; row++) '<p>line $row of the page</p>',
    ].join();
    final doc = layoutHtml(rows, css: 'p { margin: 0 }');
    expect(doc.layout.paragraphs.length, lessThanOrEqualTo(256));
  });
}
