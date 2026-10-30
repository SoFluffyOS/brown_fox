import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A negative text-indent starts the first line left of the content box with
// that much more room, as Chrome lays it out; recipetineats.com hides the
// name in its logo with `text-indent: -9999px`, which showed it.
void main() {
  double? lineX(FluffyDocument doc, String id) =>
      doc.layout.store.runs[doc.byId(id)]?.first.x;

  test('the first line starts left of the content box', () {
    final doc = layoutHtml(
      '<div id="d" style="margin-left: 100px; text-indent: -30px">abc</div>',
    );
    expect(lineX(doc, 'd'), -30);
  });

  test('text that fits the widened first line stays on it', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 50px; text-indent: -9999px">'
      'Recipe Tin Eats</div>',
      css: 'div { line-height: 20px }',
    );
    expect(lineX(doc, 'd'), -9999);
    expect(doc.boxOf('d').height, 20);
  });
}
