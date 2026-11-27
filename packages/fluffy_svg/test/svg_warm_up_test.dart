import 'package:fluffy_svg/engine.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the warm-up picture parses and draws what it holds', () async {
    final px = await renderSvg(svgWarmUpSource, width: 24, height: 24);
    // The circle of the path, filled through its class, and the corner
    // of the gradient rectangle, clipped to rounded corners.
    expect(px.at(12, 21), isNot(0xFFFFFFFF));
    expect(px.at(0, 0), 0xFFFFFFFF);
  });

  test('warming up leaves pictures drawn as before', () async {
    const source =
        '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20">'
        '<style>.a{fill:#4285f4}</style><path class="a" d="M2 2h16v16z"/>'
        '<circle cx="6" cy="14" r="3" fill="url(#g)"/><linearGradient '
        'id="g"><stop stop-color="red"/></linearGradient></svg>';
    final before = await renderSvg(source, width: 20, height: 20);
    FluffySvg.warmUp();
    final after = await renderSvg(source, width: 20, height: 20);
    for (var y = 0; y < 20; y++) {
      for (var x = 0; x < 20; x++) {
        expect(after.at(x, y), before.at(x, y));
      }
    }
  });
}
