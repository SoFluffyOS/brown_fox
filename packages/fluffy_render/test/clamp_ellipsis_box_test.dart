import 'dart:math' as math;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The ellipsis a `-webkit-line-clamp` ends its last line in counts in the
// boxes of the text or `<br>` that line ends with, as Chrome lists it: an
// inline box it culls, made of what it holds, takes it in, one with a box
// of its own does not. Ahem 10px, 10px lines, 100px wide, two lines kept.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      '.c { display: -webkit-box; -webkit-box-orient: vertical; '
      '-webkit-line-clamp: 2; overflow: hidden; width: 100px; '
      'font-size: 10px; line-height: 10px } '
      '#m { font-size: 10px }';

  /// The left, top and width of the element [id], to a hundredth.
  List<double> box(FluffyDocument doc, String id) {
    final rects = ClientRects(doc.layout).of(doc.byId(id));
    final left = rects.map((rect) => rect.left).reduce(math.min);
    final right = rects.map((rect) => rect.right).reduce(math.max);
    double hundredth(double value) => (value * 100).round() / 100;
    return [
      hundredth(left),
      hundredth(rects.first.top),
      hundredth(right - left),
    ];
  }

  /// How wide the ellipsis is, from a span that shows one.
  double ellipsis(FluffyDocument doc) => box(doc, 'm')[2];

  test('an inline box with no box of its own takes the ellipsis in', () {
    final doc = layoutHtml(
      '<div class="c">aaa bbb ccc <b id="b">ddd</b> eee fff</div>'
      '<span id="m">…</span>',
      css: css,
    );
    expect(ellipsis(doc), greaterThan(0));
    expect(box(doc, 'b'), [40, 10, 30 + ellipsis(doc)]);
  });

  test('a <br> that ends the line is as wide as the ellipsis', () {
    final doc = layoutHtml(
      '<div class="c">aaa<br>bbb<br id="r">ccc</div>'
      '<span id="m">…</span>',
      css: css,
    );
    expect(box(doc, 'r'), [30, 10, ellipsis(doc)]);
  });

  test('a box with a background of its own is as wide as its text', () {
    final doc = layoutHtml(
      '<div class="c">aaa bbb ccc <span id="s" style="background: red">'
      'ddd</span> eee fff</div>',
      css: css,
    );
    expect(box(doc, 's'), [40, 10, 30]);
  });

  test('a box before the end of the line is as wide as its text', () {
    final doc = layoutHtml(
      '<div class="c">aaa bbb <b id="b">ccc</b> ddd eee fff</div>',
      css: css,
    );
    expect(box(doc, 'b'), [0, 10, 30]);
  });
}
