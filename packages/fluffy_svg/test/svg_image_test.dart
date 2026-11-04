import 'package:fluffy_svg/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SvgImage.paint', () {
    test(
      'a picture without a viewBox is scaled to the box, as <img> does',
      () async {
        final px = await renderSvg(
          '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
          '<rect width="5" height="5" fill="#ff0000"/></svg>',
          width: 20,
          height: 20,
        );
        expect(px.at(8, 8), 0xFFFF0000);
        expect(px.at(12, 12), 0xFFFFFFFF);
      },
    );
  });
}
