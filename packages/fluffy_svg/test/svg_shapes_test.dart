import 'package:fluffy_svg/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

const int green = 0xFF00FF00;
const int white = 0xFFFFFFFF;

void main() {
  test('a circle with a negative radius draws nothing', () async {
    final px = await renderSvg(
      svg('<circle cx="50" cy="50" r="-30" fill="#00ff00"/>'),
    );
    expect(px.at(50, 50), white);
  });
}
