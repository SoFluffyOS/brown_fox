import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A range input the page draws with `appearance: none` shows the track and
// the thumb its `::-webkit-slider-runnable-track` and
// `::-webkit-slider-thumb` rules style, as Chrome lays them out: the track
// across the content box, centred in it, and the thumb in the track at the
// value, from the track's left edge to its right less the thumb (openprops'
// gradient sliders, which drew nothing).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a range input drawn by the page shows its styled track and thumb',
    () async {
      final document = layoutHtml(
        '<!DOCTYPE html><style>'
        'input { position: absolute; left: 0; top: 0; margin: 0; width: 100px;'
        ' height: 20px; appearance: none; background: transparent }'
        'input::-webkit-slider-runnable-track { height: 4px;'
        ' background: #f00 }'
        'input::-webkit-slider-thumb { appearance: none; width: 10px;'
        ' height: 10px; margin-top: -3px; background: #00f }'
        '</style><input type="range" min="0" max="100" value="50">',
        width: 120,
        height: 30,
      );
      final pixels = await renderPixels(document, width: 120, height: 30);
      // The track spans 8 to 12 down the 20px input, the whole width; the
      // thumb stands 3px above its top, at 45 to 55 across.
      expect(pixels.at(2, 10), 0xFFFF0000);
      expect(pixels.at(97, 10), 0xFFFF0000);
      expect(pixels.at(2, 6), 0xFFFFFFFF);
      expect(pixels.at(50, 6), 0xFF0000FF);
      expect(pixels.at(50, 14), 0xFF0000FF);
      expect(pixels.at(50, 16), 0xFFFFFFFF);
      expect(pixels.at(40, 6), 0xFFFFFFFF);
    },
  );
}
