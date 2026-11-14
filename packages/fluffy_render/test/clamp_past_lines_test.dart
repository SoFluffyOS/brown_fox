import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// What follows the last line a `-webkit-line-clamp` keeps is laid out on
// the lines it would have unclamped, as Chrome reports it: the block ends
// after the clamp, and overflow: hidden clips the rest. Ahem 10px, 10px
// lines, 100px wide: "aaa bbb" / "ccc ddd" / "eee fff" / "ggg".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      '.c { display: -webkit-box; -webkit-box-orient: vertical; '
      '-webkit-line-clamp: 2; overflow: hidden; width: 100px; '
      'font-size: 10px; line-height: 10px }';

  /// The left, right and top of each line of the text in the element [id],
  /// to the nearest pixel.
  List<(int, int, int)> lines(FluffyDocument doc, String id) {
    final text = doc.arena.firstChildIdx[doc.byId(id)];
    final rects = ClientRects(doc.layout).textRects(
      text,
      0,
      doc.arena.textOf(text).length,
    );
    return [
      for (final rect in rects)
        (rect.left.round(), rect.right.round(), rect.top.round()),
    ];
  }

  test('a span crossing the clamp line has its hidden lines', () {
    final doc = layoutHtml(
      '<div id="c" class="c">aaa bbb ccc <span id="s">ddd eee</span> fff '
      'ggg</div>',
      css: css,
    );
    expect(doc.boxOf('c').height, 20);
    expect(lines(doc, 's'), [(40, 70, 10), (0, 30, 20)]);
  });

  test('a span past the clamp line stands on its own line', () {
    final doc = layoutHtml(
      '<div id="c" class="c">aaa bbb ccc ddd eee fff <span id="s">ggg</span>'
      '</div>',
      css: css,
    );
    expect(doc.boxOf('c').height, 20);
    expect(lines(doc, 's'), [(0, 30, 30)]);
  });

  test('an inline block past the clamp line is placed on its line', () {
    final doc = layoutHtml(
      '<div id="c" class="c">aaa bbb ccc ddd eee <span id="i" '
      'style="display: inline-block; width: 10px; height: 10px"></span> '
      'fff</div>',
      css: css,
    );
    expect(doc.boxOf('c').height, 20);
    expect(
      [for (final value in doc.rect('i')) value.round()],
      [
        40,
        20,
        10,
        10,
      ],
    );
  });

  test('a span on the kept lines is where it was', () {
    final doc = layoutHtml(
      '<div id="c" class="c">aaa <span id="s">bbb ccc</span> ddd eee fff'
      '</div>',
      css: css,
    );
    expect(lines(doc, 's'), [(40, 70, 0), (0, 30, 10)]);
  });
}
