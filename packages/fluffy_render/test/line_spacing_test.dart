import 'package:fluffy_render/src/text/line_spacing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a size whose rounded parts differ from the rounded whole', () {
    // The test font is Ahem: ascent 0.8 em, descent 0.2 em and no gap, so at
    // 1.5px the parts round to 1 + 0 and the whole to 2.
    final spacing = LineSpacing();
    expect(spacing.browserMultiplier(null, 1.5), closeTo(1 / 1.5, 0.0001));
  });

  test('a size where both roundings agree keeps the engine height', () {
    final spacing = LineSpacing();
    expect(spacing.browserMultiplier(null, 16), isNull);
    expect(spacing.browserMultiplier(null, 20), isNull);
  });

  test('text smaller than a pixel is left alone', () {
    expect(LineSpacing().browserMultiplier(null, 0.5), isNull);
  });
}
