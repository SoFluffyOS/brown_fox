import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A gradient stop in a container's units stands where the container puts
// it on every box that draws a background, an inline one too, not only a
// block. In 20px/20px Ahem an inline box's background is 20 tall.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an inline box places a container-unit stop', () async {
    final pixels = await renderPixels(
      layoutHtml(
        '<!DOCTYPE html><div id="c"><span id="s">xxxx</span></div>',
        css:
            'body { margin: 0; background: white } '
            '#c { container-type: inline-size; width: 200px; '
            'font: 20px/20px Ahem; color: transparent } '
            '#s { --px: calc(100cqi / 100); background: linear-gradient('
            'red, red calc(3 * var(--px)), blue calc(3 * var(--px))) }',
        width: 200,
        height: 20,
      ),
      width: 200,
      height: 20,
    );
    expect(pixels.at(20, 3), 0xFFFF0000);
    expect(pixels.at(20, 12), 0xFF0000FF);
  });
}
