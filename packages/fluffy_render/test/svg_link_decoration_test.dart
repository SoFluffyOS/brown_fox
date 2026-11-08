import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The underline of a link around an inline <svg> does not reach the text
// inside it, as no text decoration reaches into an atomic inline; one an
// element of the SVG asks for is drawn, in that element's fill. The text is
// left unfilled, so any ink is a decoration line. Stripe's sign-in button
// cuts its label out of a mask in an <svg> inside an underlined link.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> inkOf(String group) async {
    final doc = layoutHtml(
      '<a href="#" style="text-decoration:underline">'
      '<svg width="100" height="40" style="display:block"><g $group>'
      '<text x="0" y="20" font-size="16" fill="none">xxxx</text>'
      '</g></svg></a>',
      css: 'body { margin: 0 }',
      width: 120,
      height: 60,
    );
    final px = await renderPixels(doc, width: 120, height: 60);
    return px.inkIn(0, 0, 100, 40);
  }

  test('a link around an inline svg does not underline its text', () async {
    expect(await inkOf(''), 0);
  });

  test('an element of the svg that asks for an underline has one', () async {
    expect(
      await inkOf('style="text-decoration:underline" fill="black"'),
      greaterThan(0),
    );
  });
}
