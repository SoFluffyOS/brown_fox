import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a rounded box clips what overflows it to its padding box, inside '
      'its border', () async {
    final doc = layoutHtml(
      '<div style="margin:0;width:100px;height:60px;border:6px solid black;'
      'border-radius:40px/20px;overflow:hidden">'
      '<div style="width:200px;height:200px;background:red"></div></div>',
    );
    final pixels = await renderPixels(doc, width: 130, height: 90);
    // The top border's middle, and on the curve of its corner.
    expect(pixels.at(56, 3), 0xFF000000);
    expect(pixels.at(10, 10), isNot(0xFFFF0000));
    expect(pixels.at(56, 30), 0xFFFF0000);
  });

  test('an elliptical corner is as tall as its vertical radius', () async {
    final doc = layoutHtml(
      '<div style="margin:0;width:100px;height:60px;background:black;'
      'border-radius:40px/20px"></div>',
    );
    final pixels = await renderPixels(doc, width: 130, height: 90);
    // 20px down the left side the curve has ended; 40px along the top it
    // has too, and a circle of 40px would still leave this corner white.
    expect(pixels.at(1, 21), 0xFF000000);
    expect(pixels.at(41, 1), 0xFF000000);
    expect(pixels.at(4, 4), 0xFFFFFFFF);
  });
}
