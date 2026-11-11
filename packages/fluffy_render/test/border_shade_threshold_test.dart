import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome shades an inset border near black as it shades black: lightened
// first, the dark side drawn in that and the light side lightened again.
// One near white keeps its own color on its light side. Whether a color is
// near is how far it is from black or white against how far #202020 or
// #EBEBEB is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(int, int)> sides(String color) async {
    final pixels = await renderPixels(
      layoutHtml(
        '<!DOCTYPE html><div style="border:1px inset $color"></div>',
        css:
            'body { margin: 0; background: rgb(136, 136, 136) } '
            'div { width: 100px; height: 0 }',
        width: 100,
        height: 10,
      ),
      width: 100,
      height: 10,
    );
    return (pixels.at(50, 0) & 0xFF, pixels.at(50, 1) & 0xFF);
  }

  test('near white keeps its color on the light side', () async {
    expect(await sides('rgb(238,238,238)'), (154, 238));
    expect(await sides('rgb(230,230,230)'), (146, 255));
  });

  test('near black is shaded as black is', () async {
    expect(await sides('rgb(24,24,24)'), (108, 192));
    expect(await sides('rgb(16,16,16)'), (100, 184));
    expect(await sides('rgb(40,40,40)'), (0, 124));
    expect(await sides('black'), (84, 168));
  });
}
