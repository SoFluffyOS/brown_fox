import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide. An inside marker whose `::marker` content
/// is empty, `none` or white space shows nothing and, as in Chrome, takes no
/// room at the start of the line: the `summary::marker { content: "" }`
/// reset leaves the summary's text at its start.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double textLeft(FluffyDocument doc, String id) {
    final arena = doc.layout.arena;
    final text = arena.firstChildIdx[doc.byId(id)];
    final rects = ClientRects(doc.layout);
    return rects.textRects(text, 0, arena.textOf(text).length).first.left;
  }

  const list =
      '<ul style="list-style-position:inside;margin:0;padding:0;'
      'font:10px/10px Ahem"><li id="a">abc</li></ul>';

  test('an inside disc takes room before the text', () {
    final doc = layoutHtml(list);
    expect(textLeft(doc, 'a'), greaterThan(5));
  });

  test('an empty, none or blank marker content takes none', () {
    for (final content in ['""', 'none', '" "']) {
      final doc = layoutHtml(list, css: 'li::marker { content: $content }');
      expect(textLeft(doc, 'a'), closeTo(0, 0.01), reason: content);
    }
  });

  test('a summary with an empty marker starts its text at its edge', () {
    const summary =
        '<details><summary id="s" style="font:10px/10px Ahem">abc'
        '</summary>x</details>';
    expect(textLeft(layoutHtml(summary), 's'), greaterThan(5));
    final doc = layoutHtml(summary, css: 'summary::marker { content: "" }');
    expect(textLeft(doc, 's'), closeTo(0, 0.01));
  });
}
