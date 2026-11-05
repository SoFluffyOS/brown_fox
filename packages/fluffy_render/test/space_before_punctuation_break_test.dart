import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome lets a line wrap after any space, where the Unicode rules the text
// engine follows keep a space with the punctuation after it, as in
// "word ,word" or "word )": the lines break there as in Chrome, and
// offsets in the text still find the characters they name. Plain text is
// broken in Dart, at spaces alone, so the text engine is asked here.
FluffyDocument _layout(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.layout.plainLines.enabled = false;
  document.extraSheets.add('body { margin: 0 }');
  document.loadString(html);
  document.pump(400, 600);
  return document;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<double>> rectsOf(FluffyDocument doc, int start, int end) {
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    return [
      for (final rect in ClientRects(doc.layout).textRects(text, start, end))
        [
          rect.left.roundToDouble(),
          rect.top.roundToDouble(),
          rect.width.roundToDouble(),
          rect.height.roundToDouble(),
        ],
    ];
  }

  for (final mark in [',', '.', ':', ';', ')', ']', '/', '،']) {
    test('a line wraps after the space before "$mark"', () {
      final doc = _layout(
        '<div id="d" style="width:110px;font:10px/10px Ahem">'
        'aaaa bbbb ${mark}cccc dd</div>',
      );
      expect(rectsOf(doc, 5, 9), [
        [50, 0, 40, 10],
      ]);
      expect(rectsOf(doc, 10, 15), [
        [0, 10, 50, 10],
      ]);
      expect(rectsOf(doc, 16, 18), [
        [60, 10, 20, 10],
      ]);
    });
  }

  test('offsets after several such spaces find their characters', () {
    final doc = _layout(
      '<div id="d" style="width:300px;font:10px/10px Ahem">'
      'aa ,b ,c dd</div>',
    );
    expect(rectsOf(doc, 9, 11), [
      [90, 0, 20, 10],
    ]);
  });
}
