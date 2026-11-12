import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A gradient is a border image too, sized to the border box and sliced as
// an image is, as Chrome draws `border-image: linear-gradient(...) 1`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;
  const white = 0xFFFFFFFF;

  Future<Pixels> render(String borderImage) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div style="width:80px;height:40px;'
      'border:10px solid black;border-image:$borderImage"></div>',
      css: 'body { margin: 0; background: white }',
      width: 120,
      height: 70,
    ),
    width: 120,
    height: 70,
  );

  test('a gradient fills the border', () async {
    final pixels = await render('linear-gradient(red,red) 1');
    expect(pixels.at(5, 30), red);
    expect(pixels.at(50, 5), red);
    expect(pixels.at(95, 55), red);
    // Without `fill` the middle is left alone.
    expect(pixels.at(50, 30), white);
  });

  test('it runs across the whole border box', () async {
    final pixels = await render(
      'linear-gradient(90deg,red 50%,blue 50%) 1 stretch',
    );
    expect(pixels.at(20, 5), red);
    expect(pixels.at(80, 5), blue);
    expect(pixels.at(80, 55), blue);
  });

  test('fill paints the middle with it', () async {
    final pixels = await render('linear-gradient(red,red) 10 fill');
    expect(pixels.at(50, 30), red);
  });
}
