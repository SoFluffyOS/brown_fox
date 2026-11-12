import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `border-image-outset` grows the area a border image is drawn in past the
// border box, as a full-bleed rule drawn with
// `border-image: linear-gradient(...) 1; border-image-outset: 0 100vw` does
// in Chrome. The `border-image` shorthand sets it too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const white = 0xFFFFFFFF;

  // A 40px box 30px in, its 4px top border drawn by a red border image.
  Future<Pixels> render(String declarations) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div style="margin-left:30px;width:40px;height:10px;'
      'border-top:4px solid black;$declarations"></div>',
      css: 'body { margin: 0; background: white }',
      width: 100,
      height: 20,
    ),
    width: 100,
    height: 20,
  );

  const image = 'border-image:linear-gradient(red,red) 1';

  test('the longhand grows the image past the box', () async {
    final pixels = await render('$image;border-image-outset:0 20px');
    expect(pixels.at(50, 2), red);
    expect(pixels.at(15, 2), red);
    expect(pixels.at(85, 2), red);
    expect(pixels.at(5, 2), white);
  });

  test('a length in viewport units grows it by the viewport', () async {
    final pixels = await render('$image;border-image-outset:0 10vw');
    expect(pixels.at(22, 2), red);
    expect(pixels.at(18, 2), white);
  });

  test('a number grows it by that many border widths', () async {
    // 2px side borders: five of them reach 10px past the box, from 20px.
    final pixels = await render(
      'border-left:2px solid black;border-right:2px solid black;$image;'
      'border-image-outset:0 5',
    );
    expect(pixels.at(22, 2), red);
    expect(pixels.at(18, 2), white);
  });

  test('the shorthand sets it from its third part', () async {
    final pixels = await render(
      'border-image:linear-gradient(red,red) 1 / 1 / 0 20px',
    );
    expect(pixels.at(15, 2), red);
  });

  test('a shorthand after the longhand resets it', () async {
    final pixels = await render('border-image-outset:0 20px;$image');
    expect(pixels.at(15, 2), white);
    expect(pixels.at(50, 2), red);
  });
}
