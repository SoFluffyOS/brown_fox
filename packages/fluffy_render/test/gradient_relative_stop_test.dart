import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A gradient stop placed in em, rem or a container's units stands where
// those units put it for the box painted, as in Chrome, which drew
// basecamp's 4px column bars from calc(4 * var(--px)) with
// --px: calc(100cqi / 1088). The stop took only the pixels of its length,
// none here, so the first color filled nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String background, {String css = ''}) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div id="c"><div id="g"></div></div>',
      css:
          'body { margin: 0; background: white } '
          '#c { container-type: inline-size; width: 200px } '
          '#g { height: 20px; font-size: 20px; '
          'background: $background } $css',
      width: 200,
      height: 20,
    ),
    width: 200,
    height: 20,
  );

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;

  test('a stop in em is placed by the box font size', () async {
    final pixels = await render(
      'linear-gradient(red, red 0.3em, blue 0.3em)',
    );
    expect(pixels.at(50, 3), red);
    expect(pixels.at(50, 8), blue);
  });

  test('a stop in container units is placed by the container', () async {
    final pixels = await render(
      'linear-gradient(red, red calc(3 * var(--px)), blue calc(3 * var(--px)))',
      css: '#g { --px: calc(100cqi / 100) }',
    );
    expect(pixels.at(50, 4), red);
    expect(pixels.at(50, 8), blue);
  });
}
