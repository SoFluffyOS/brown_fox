import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// recipetineats.com draws its nav label as gradient text whose background
// slides: an inline span with `background-clip: text`, a transparent fill and
// an animated `background-position`. It was invisible in the engine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const html = '<a href="#"><span>MMMM MMMM</span></a>';
  const css =
      '@keyframes slide { 0% { background-position: -30% 0 } '
      '33.3333%, to { background-position: -230% 0 } } '
      'body { margin: 0; font: 800 30px/40px sans-serif } '
      'span { -webkit-text-fill-color: transparent; '
      '-webkit-background-clip: text; background-clip: text; '
      'background-image: repeating-linear-gradient(90deg, #3d3d3d, #3d3d3d 40%, '
      '#f1b05c 50%, #3d3d3d 60%, #3d3d3d); background-position: 0 100%; '
      'background-size: 200% auto; color: transparent }';

  Future<int> ink({String extra = '', double after = -1}) async {
    final doc = layoutHtml(
      html,
      css: '$css $extra',
      width: 300,
      height: 60,
    );
    if (after >= 0) {
      doc.animations.tick(0);
      doc.animations.tick(after);
      doc.commitAnimations();
    }
    final pixels = await renderPixels(doc, width: 300, height: 60);
    return pixels.inkIn(0, 0, 300, 60);
  }

  test('a static gradient text shows its glyphs', () async {
    expect(await ink(), greaterThan(5000));
  });

  test(
    'a gradient positioned far from the text still tiles under it',
    () async {
      for (final at in ['-30% 0', '-230% 0', '230% 0', '-200% 100%']) {
        expect(
          await ink(extra: 'span { background-position: $at }'),
          greaterThan(5000),
          reason: at,
        );
      }
    },
  );

  test('an animated gradient text shows its glyphs', () async {
    const animated = 'span { animation: slide 3s linear infinite }';
    expect(await ink(extra: animated), greaterThan(5000));
    for (final at in [1, 500, 1000, 2000, 10000]) {
      expect(
        await ink(extra: animated, after: at.toDouble()),
        greaterThan(5000),
        reason: 'after $at ms',
      );
    }
  });
}
