import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A float met right after a `<br>` stands on the line the break starts, as
// Chrome places it: below the line the break ends, with the text after it
// beside it. Ahem 10px, 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      'div { width: 100px; line-height: 10px; font-size: 10px; '
      'display: flow-root } '
      '.l { float: left; width: 20px; height: 15px } '
      '.r { float: right; width: 20px; height: 15px }';

  /// The left, right and top of each line of the text node [nth] (from 0)
  /// directly in [id], to the nearest pixel.
  List<(int, int, int)> lines(FluffyDocument doc, String id, int nth) {
    var text = doc.arena.firstChildIdx[doc.byId(id)];
    var seen = -1;
    while (true) {
      if (!doc.arena.isElement(text)) seen++;
      if (seen == nth) break;
      text = doc.arena.nextSiblingIdx[text];
    }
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

  test('a float between a <br> and text stands on the next line', () {
    final doc = layoutHtml(
      '<div id="d">aa<br><span id="f" class="l"></span>bb</div>',
      css: css,
    );
    expect(doc.rect('f'), [0, 10, 20, 15]);
    expect(lines(doc, 'd', 0), [(0, 20, 0)]);
    expect(lines(doc, 'd', 1), [(20, 40, 10)]);
    expect(doc.boxOf('d').height, 25);
  });

  test('a float after a closing <br> stands below the text', () {
    final doc = layoutHtml(
      '<div id="d">aa<br><span id="f" class="l"></span></div>',
      css: css,
    );
    expect(doc.rect('f'), [0, 10, 20, 15]);
    expect(lines(doc, 'd', 0), [(0, 20, 0)]);
    expect(doc.boxOf('d').height, 25);
  });

  test('a right float and two floats after a <br>', () {
    final doc = layoutHtml(
      '<div id="d">aa<br><span id="f" class="r"></span>bb</div>'
      '<div id="e">aa<br><span id="g" class="l"></span>'
      '<span id="h" class="l"></span>bb</div>',
      css: css,
    );
    expect(doc.rect('f'), [80, 10, 20, 15]);
    expect(lines(doc, 'd', 1), [(0, 20, 10)]);
    expect(doc.rect('g'), [0, 35, 20, 15]);
    expect(doc.rect('h'), [20, 35, 20, 15]);
    expect(lines(doc, 'e', 1), [(40, 60, 35)]);
  });

  test('a float after a <br> that wraps its line, and after two', () {
    final doc = layoutHtml(
      '<div id="d">aaa bbb ccc<br><span id="f" class="l"></span>dd</div>'
      '<div id="e">aa<br><br><span id="g" class="l"></span>bb</div>',
      css: css,
    );
    // "aaa bbb" and "ccc" (100px), then the float with "dd" beside it.
    expect(doc.rect('f'), [0, 20, 20, 15]);
    expect(lines(doc, 'd', 1), [(20, 40, 20)]);
    expect(doc.boxOf('d').height, 35);
    expect(doc.rect('g'), [0, 55, 20, 15]);
    expect(lines(doc, 'e', 1), [(20, 40, 55)]);
  });

  test('a float before the text of a line still stands on that line', () {
    final doc = layoutHtml(
      '<div id="d">aa <span id="f" class="l"></span>bb</div>',
      css: css,
    );
    expect(doc.rect('f'), [0, 0, 20, 15]);
    expect(lines(doc, 'd', 1), [(50, 70, 0)]);
  });
}
