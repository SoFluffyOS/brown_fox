import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A box's background fills whole pixels of the screen, as Chrome snaps a
/// box's rect: each edge to the nearest pixel.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a background at fractions of a pixel fills whole pixels', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="position:absolute;left:10.4px;top:0;'
      'width:20.3px;height:10px;background:#000"></div>',
      width: 60,
      height: 20,
    );
    final one = await renderPixels(document, width: 60, height: 20);
    // 10.4 to 30.7 fills pixels 10 to 30.
    expect(
      [one.at(9, 5), one.at(10, 5), one.at(30, 5), one.at(31, 5)],
      [
        0xFFFFFFFF,
        0xFF000000,
        0xFF000000,
        0xFFFFFFFF,
      ],
    );
    // On a screen of two pixels to one, 20.8 to 61.4 fills 21 to 60.
    final two = await renderPixels(document, width: 60, height: 20, scale: 2);
    expect(
      [two.at(20, 5), two.at(21, 5), two.at(60, 5), two.at(61, 5)],
      [
        0xFFFFFFFF,
        0xFF000000,
        0xFF000000,
        0xFFFFFFFF,
      ],
    );
  });
}
