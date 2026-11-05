import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// Where Chrome breaks a line between two characters otherwise than the
// Unicode rules the text engine follows (checked with tool/line_probe.sh,
// page breakpairs): it keeps "!", "}", "|" and "\" with a letter or digit
// after them, wraps before "(" after "&", "*", "=", "#", "~" or a quote that
// follow a word, and after a hyphen that starts a word, within a text and
// across texts, and after the space before a comma that ends the text
// before. Offsets in the text still find the characters they name. Plain
// text is broken in Dart, at spaces alone, so the text engine is asked
// here.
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

  List<double> rectOf(FluffyDocument doc, String id, int start, int end) {
    final text = doc.arena.firstChildIdx[doc.byId(id)];
    final rect = ClientRects(doc.layout).textRects(text, start, end).first;
    return [
      rect.left.roundToDouble(),
      rect.top.roundToDouble(),
      rect.width.roundToDouble(),
    ];
  }

  for (final mark in ['!', '}', '|', r'\']) {
    test('no line wraps between "$mark" and the letter after it', () {
      final doc = _layout(
        '<div id="d" style="width:60px;font:10px/10px Ahem">'
        'aaaa bbbb${mark}cccc dd</div>',
      );
      // "bbbb!cccc" overflows its own line whole.
      expect(rectOf(doc, 'd', 10, 14), [50, 10, 40]);
    });
  }

  for (final mark in ['&', '*', '=', '#', '~', '"']) {
    test('a line wraps before "(" after "$mark"', () {
      final doc = _layout(
        '<div id="d" style="width:70px;font:10px/10px Ahem">'
        'aaaa bbbb$mark(ccc dd</div>',
      );
      expect(rectOf(doc, 'd', 10, 14), [0, 20, 40]);
    });
  }

  test('a line wraps after a hyphen that starts a word', () {
    final doc = _layout(
      '<div id="d" style="width:65px;font:10px/10px Ahem">'
      'aaaa -bbbbbb cc</div>',
    );
    expect(rectOf(doc, 'd', 5, 6), [50, 0, 10]);
    expect(rectOf(doc, 'd', 6, 12), [0, 10, 60]);
  });

  test('a line wraps after a space that ends the text before a comma', () {
    final doc = _layout(
      '<div id="d" style="width:110px;font:10px/10px Ahem">'
      'aaaa <i id="i">bbbbb </i>, <span id="s">cc</span> dd</div>',
    );
    expect(rectOf(doc, 's', 0, 2), [20, 10, 20]);
    final comma = doc.arena.nextSiblingIdx[doc.byId('i')];
    final rect = ClientRects(doc.layout).textRects(comma, 0, 1).first;
    expect([rect.left, rect.top], [0, 10]);
  });

  test('no line wraps before a comma that follows an element with no space '
      'between, though a space follows the comma', () {
    final doc = _layout(
      '<div id="d" style="width:100px;font:10px/10px Ahem">'
      'aaaa <b id="b">bbbbb</b>, cc</div>',
    );
    expect(rectOf(doc, 'b', 0, 5), [0, 10, 50]);
  });
}
