import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A text node of white space alone keeps the space it collapses to, so an
/// inline box that ends with it reaches over that space, as Chrome lists
/// it (Lobsters' story titles, a link and the line break after it in a
/// span; probe wsspan).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> rightEdges(FluffyDocument page, String id) => [
    for (final rect in ClientRects(page.layout).of(page.byId(id)))
      rect.right.roundToDouble(),
  ];

  test('a span ending in white space alone reaches over its space', () {
    final page = layoutHtml(
      '<div style="font:10px/1 Ahem"><span id="s"><a>ab</a>\n  </span>\n'
      '  <b>c</b></div>',
    );
    expect(rightEdges(page, 's'), [20, 30]);
  });

  test('white space at the start of a line keeps no rect', () {
    final page = layoutHtml(
      '<div style="font:10px/1 Ahem"><span id="s">\n  <a>ab</a></span></div>',
    );
    expect(rightEdges(page, 's'), [20]);
  });
}
